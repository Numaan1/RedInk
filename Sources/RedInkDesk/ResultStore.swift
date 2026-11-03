import Foundation
import Observation
import RedInkCore

/// What the app remembers about one paper while the student is working: the marks
/// given so far and the drafts it is holding. Saved sittings are not here — they are
/// their own immutable files, because a work-in-progress document must not be able to
/// rewrite history by accident.
package struct PaperProgress: Codable {
    package var paperID: UUID
    package var results: [UUID: MarkResult] = [:]
    package var drafts: [UUID: String] = [:]

    package init(paperID: UUID) {
        self.paperID = paperID
    }

    private enum CodingKeys: String, CodingKey {
        case paperID, results, drafts
    }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paperID = try c.decode(UUID.self, forKey: .paperID)
        results = try c.decodeIfPresent([UUID: MarkResult].self, forKey: .results) ?? [:]
        drafts = try c.decodeIfPresent([UUID: String].self, forKey: .drafts) ?? [:]
    }

    package var markedPartCount: Int { results.count }
    package var earnedSoFar: Int { results.values.reduce(0) { $0 + $1.awarded } }
    package var unresolvedCount: Int { results.values.reduce(0) { $0 + $1.stats.unclearCount } }
}

package struct Attempt: Identifiable, Codable {
    package var id: UUID
    package var date: Date
    package var marks: Int
    package var available: Int
    package var unresolved: Int
    /// Which paper this was marked from — kept so the archive can group and name a
    /// sitting after that paper has left the shelf.
    package var paperID: UUID
    /// The paper's own name and front-matter, copied in at the time. A sitting is
    /// read out of this record alone, so it survives the file leaving the shelf.
    package var paperTitle: String
    package var paperLabel: String
    /// The results are copied in, not referenced. Re-marking a part replaces it in
    /// the paper's progress, and a sitting that loses its rows as the student works
    /// is not a record of anything.
    package var results: [MarkResult]
    package var thumbnail: String?

    package init(date: Date, paper: WrittenPaper, results: [MarkResult], thumbnail: String?) {
        id = UUID()
        self.date = date
        marks = results.reduce(0) { $0 + $1.awarded }
        unresolved = results.reduce(0) { $0 + $1.stats.unclearCount }
        available = paper.totalMarks
        paperID = paper.id
        paperTitle = paper.title
        paperLabel = "\(paper.syllabus)/\(paper.component)"
        self.results = results.sorted { ($0.questionNumber, $0.partLabel) < ($1.questionNumber, $1.partLabel) }
        self.thumbnail = thumbnail
    }

    package var revisionLabel: String { "\(paperLabel) · \(date.shortStamp)" }
}

@Observable
package final class ResultStore {
    package private(set) var progressByPaper: [UUID: PaperProgress] = [:]
    package private(set) var sittings: [Attempt] = []
    @ObservationIgnored private var sittingsLoaded = false
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    package init() {}

    package func load(paperID: UUID) {
        guard progressByPaper[paperID] == nil else { return }
        progressByPaper[paperID] = read(paperID) ?? PaperProgress(paperID: paperID)
    }

    package func progress(_ paperID: UUID) -> PaperProgress {
        progressByPaper[paperID] ?? PaperProgress(paperID: paperID)
    }

    package func result(for partID: UUID, in paperID: UUID) -> MarkResult? {
        progress(paperID).results[partID]
    }

    package func draft(for partID: UUID, in paperID: UUID) -> String {
        progress(paperID).drafts[partID] ?? ""
    }

    package func setDraft(_ text: String, for partID: UUID, in paperID: UUID) {
        load(paperID: paperID)
        progressByPaper[paperID]?.drafts[partID] = text
        persist(paperID)
    }

    package func record(_ result: MarkResult) {
        load(paperID: result.paperID)
        progressByPaper[result.paperID]?.results[result.partID] = result
        progressByPaper[result.paperID]?.drafts[result.partID] = result.answerText
        persist(result.paperID)
    }

    package func removeMark(for partID: UUID, in paperID: UUID) {
        load(paperID: paperID)
        progressByPaper[paperID]?.results.removeValue(forKey: partID)
        persist(paperID)
    }

    /// A sitting ends when the whole paper has been answered or the student says
    /// stop. The marks at that moment are frozen, so a later re-mark cannot rewrite
    /// history — and because each one is its own file, a store still holding an old
    /// copy of the paper's progress cannot overwrite them by saving.
    @discardableResult
    package func sealAttempt(for paper: WrittenPaper, thumbnail: String?) -> Bool {
        load(paperID: paper.id)
        let results = Array(progress(paper.id).results.values.sorted {
            ($0.questionNumber, $0.partLabel) < ($1.questionNumber, $1.partLabel)
        })
        guard !results.isEmpty else { return false }
        let attempt = Attempt(date: Date(), paper: paper, results: results, thumbnail: thumbnail)
        guard let data = try? encoder.encode(attempt) else { return false }
        do {
            try data.write(to: sittingURL(attempt.id), options: .atomic)
        } catch {
            return false
        }
        loadSittings(force: true)
        return true
    }

    /// The sittings for one paper, newest first.
    package func attempts(for paperID: UUID) -> [Attempt] {
        loadSittings()
        return sittings.filter { $0.paperID == paperID }
    }

    /// Every sitting on the desk, newest first. Each one carries the marks and the
    /// paper's name with it, so nothing here needs the shelf to make sense.
    package func allAttempts() -> [Attempt] {
        loadSittings()
        return sittings
    }

    /// Read once per store and then kept, so a view body never walks the folder.
    /// The archive is the only place that wants every paper at once.
    package func loadSittings(force: Bool = false) {
        guard force || !sittingsLoaded else { return }
        DeskPaths.ensureFolders()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: DeskPaths.sittings.path)) ?? []
        var out: [Attempt] = []
        for name in names where name.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: DeskPaths.file(name, in: DeskPaths.sittings)),
                  let attempt = try? decoder.decode(Attempt.self, from: data) else { continue }
            out.append(attempt)
        }
        sittings = out.sorted { $0.date > $1.date }
        sittingsLoaded = true
    }

    private func url(_ paperID: UUID) -> URL {
        DeskPaths.file("\(paperID.uuidString).json", in: DeskPaths.results)
    }

    private func sittingURL(_ attemptID: UUID) -> URL {
        DeskPaths.file("\(attemptID.uuidString).json", in: DeskPaths.sittings)
    }

    private func read(_ paperID: UUID) -> PaperProgress? {
        guard let data = try? Data(contentsOf: url(paperID)) else { return nil }
        return try? decoder.decode(PaperProgress.self, from: data)
    }

    private func persist(_ paperID: UUID) {
        guard let progress = progressByPaper[paperID] else { return }
        guard let data = try? encoder.encode(progress) else { return }
        try? data.write(to: url(paperID), options: .atomic)
    }
}
