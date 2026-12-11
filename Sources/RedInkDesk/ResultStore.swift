import Foundation
import Observation
import RedInkCore

/// What the app remembers about one paper while the student is working: the marks
/// given so far and the drafts it is holding. Saved sittings are not here — they are
/// their own immutable files, because a work-in-progress document must not be able to
/// rewrite history by accident.
public struct PaperProgress: Codable {
    public var paperID: UUID
    public var results: [UUID: MarkResult] = [:]
    public var drafts: [UUID: String] = [:]

    public init(paperID: UUID) {
        self.paperID = paperID
    }

    private enum CodingKeys: String, CodingKey {
        case paperID, results, drafts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paperID = try c.decode(UUID.self, forKey: .paperID)
        results = try c.decodeIfPresent([UUID: MarkResult].self, forKey: .results) ?? [:]
        drafts = try c.decodeIfPresent([UUID: String].self, forKey: .drafts) ?? [:]
    }

    public var markedPartCount: Int { results.count }
    public var earnedSoFar: Int { results.values.reduce(0) { $0 + $1.awarded } }
    public var unresolvedCount: Int { results.values.reduce(0) { $0 + $1.stats.unclearCount } }
}

public struct Attempt: Identifiable, Codable {
    public var id: UUID
    public var date: Date
    public var marks: Int
    public var available: Int
    public var unresolved: Int
    /// Which paper this was marked from — kept so the archive can group and name a
    /// sitting after that paper has left the shelf.
    public var paperID: UUID
    /// The paper's own name and front-matter, copied in at the time. A sitting is
    /// read out of this record alone, so it survives the file leaving the shelf.
    public var paperTitle: String
    public var paperLabel: String
    /// The results are copied in, not referenced. Re-marking a part replaces it in
    /// the paper's progress, and a sitting that loses its rows as the student works
    /// is not a record of anything.
    public var results: [MarkResult]
    public var thumbnail: String?

    public init(date: Date, paper: WrittenPaper, results: [MarkResult], thumbnail: String?) {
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

    public var revisionLabel: String { "\(paperLabel) · \(date.shortStamp)" }
}

@Observable
public final class ResultStore {
    public private(set) var progressByPaper: [UUID: PaperProgress] = [:]
    public private(set) var sittings: [Attempt] = []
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

    public init() {}

    public func load(paperID: UUID) {
        guard progressByPaper[paperID] == nil else { return }
        progressByPaper[paperID] = read(paperID) ?? PaperProgress(paperID: paperID)
    }

    public func progress(_ paperID: UUID) -> PaperProgress {
        progressByPaper[paperID] ?? PaperProgress(paperID: paperID)
    }

    public func result(for partID: UUID, in paperID: UUID) -> MarkResult? {
        progress(paperID).results[partID]
    }

    public func draft(for partID: UUID, in paperID: UUID) -> String {
        progress(paperID).drafts[partID] ?? ""
    }

    public func setDraft(_ text: String, for partID: UUID, in paperID: UUID) {
        load(paperID: paperID)
        progressByPaper[paperID]?.drafts[partID] = text
        persist(paperID)
    }

    public func record(_ result: MarkResult) {
        load(paperID: result.paperID)
        progressByPaper[result.paperID]?.results[result.partID] = result
        progressByPaper[result.paperID]?.drafts[result.partID] = result.answerText
        persist(result.paperID)
    }

    public func removeMark(for partID: UUID, in paperID: UUID) {
        load(paperID: paperID)
        progressByPaper[paperID]?.results.removeValue(forKey: partID)
        persist(paperID)
    }

    /// A sitting ends when the whole paper has been answered or the student says
    /// stop. The marks at that moment are frozen, so a later re-mark cannot rewrite
    /// history — and because each one is its own file, a store still holding an old
    /// copy of the paper's progress cannot overwrite them by saving.
    @discardableResult
    public func sealAttempt(for paper: WrittenPaper, thumbnail: String?) -> Bool {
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
    public func attempts(for paperID: UUID) -> [Attempt] {
        loadSittings()
        return sittings.filter { $0.paperID == paperID }
    }

    /// Every sitting on the desk, newest first. Each one carries the marks and the
    /// paper's name with it, so nothing here needs the shelf to make sense.
    public func allAttempts() -> [Attempt] {
        loadSittings()
        return sittings
    }

    /// Read once per store and then kept, so a view body never walks the folder.
    /// The archive is the only place that wants every paper at once.
    public func loadSittings(force: Bool = false) {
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
