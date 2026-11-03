import Foundation
import RedInkCore

/// What the app remembers about one paper: the marks it has given, the drafts it
/// is holding, and every sitting the student has been through.
struct PaperProgress: Codable {
    var paperID: UUID
    var results: [UUID: MarkResult] = [:]
    var drafts: [UUID: String] = [:]
    var attempts: [Attempt] = []

    init(paperID: UUID) {
        self.paperID = paperID
    }

    private enum CodingKeys: String, CodingKey {
        case paperID, results, drafts, attempts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paperID = try c.decode(UUID.self, forKey: .paperID)
        results = try c.decodeIfPresent([UUID: MarkResult].self, forKey: .results) ?? [:]
        drafts = try c.decodeIfPresent([UUID: String].self, forKey: .drafts) ?? [:]
        attempts = try c.decodeIfPresent([Attempt].self, forKey: .attempts) ?? []
    }

    var markedPartCount: Int { results.count }
    var earnedSoFar: Int { results.values.reduce(0) { $0 + $1.awarded } }
    var unresolvedCount: Int { results.values.reduce(0) { $0 + $1.stats.unclearCount } }
}

struct Attempt: Identifiable, Codable {
    var id: UUID
    var date: Date
    var marks: Int
    var available: Int
    var unresolved: Int
    /// The results are copied in, not referenced. Re-marking a part replaces it in
    /// the paper's progress, and a sitting that loses its rows as the student works
    /// is not a record of anything.
    var results: [MarkResult]
    var thumbnail: String?

    init(date: Date, results: [MarkResult], available: Int, thumbnail: String?) {
        id = UUID()
        self.date = date
        marks = results.reduce(0) { $0 + $1.awarded }
        unresolved = results.reduce(0) { $0 + $1.stats.unclearCount }
        self.available = available
        self.results = results.sorted { ($0.questionNumber, $0.partLabel) < ($1.questionNumber, $1.partLabel) }
        self.thumbnail = thumbnail
    }
}

@Observable
final class ResultStore {
    private(set) var progressByPaper: [UUID: PaperProgress] = [:]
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

    func load(paperID: UUID) {
        guard progressByPaper[paperID] == nil else { return }
        progressByPaper[paperID] = read(paperID) ?? PaperProgress(paperID: paperID)
    }

    func progress(_ paperID: UUID) -> PaperProgress {
        progressByPaper[paperID] ?? PaperProgress(paperID: paperID)
    }

    func result(for partID: UUID, in paperID: UUID) -> MarkResult? {
        progress(paperID).results[partID]
    }

    func draft(for partID: UUID, in paperID: UUID) -> String {
        progress(paperID).drafts[partID] ?? ""
    }

    func setDraft(_ text: String, for partID: UUID, in paperID: UUID) {
        load(paperID: paperID)
        progressByPaper[paperID]?.drafts[partID] = text
        persist(paperID)
    }

    func record(_ result: MarkResult) {
        load(paperID: result.paperID)
        progressByPaper[result.paperID]?.results[result.partID] = result
        progressByPaper[result.paperID]?.drafts[result.partID] = result.answerText
        persist(result.paperID)
    }

    func removeMark(for partID: UUID, in paperID: UUID) {
        load(paperID: paperID)
        progressByPaper[paperID]?.results.removeValue(forKey: partID)
        persist(paperID)
    }

    /// A sitting ends when the whole paper has been answered or the student says
    /// stop. The marks at that moment are frozen, so a later re-mark cannot rewrite
    /// history.
    func sealAttempt(in paperID: UUID, available: Int, thumbnail: String?) {
        load(paperID: paperID)
        let results = Array(progress(paperID).results.values.sorted {
            ($0.questionNumber, $0.partLabel) < ($1.questionNumber, $1.partLabel)
        })
        guard !results.isEmpty else { return }
        let attempt = Attempt(date: Date(), results: results, available: available, thumbnail: thumbnail)
        progressByPaper[paperID]?.attempts.append(attempt)
        persist(paperID)
    }

    /// Every sitting, newest first. The paper is resolved by the caller, because a
    /// sitting outlives the file it was marked from.
    func allAttempts() -> [(attempt: Attempt, paperID: UUID)] {
        DeskPaths.ensureFolders()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: DeskPaths.results.path)) ?? []
        var out: [(attempt: Attempt, paperID: UUID)] = []
        for name in names where name.hasSuffix(".json") {
            guard let progress = read(name.dropLast(5).description) else { continue }
            for attempt in progress.attempts {
                out.append((attempt, progress.paperID))
            }
        }
        return out.sorted { $0.attempt.date > $1.attempt.date }
    }

    private func url(_ paperID: UUID) -> URL {
        DeskPaths.file("\(paperID.uuidString).json", in: DeskPaths.results)
    }

    private func read(_ paperID: UUID) -> PaperProgress? {
        guard let data = try? Data(contentsOf: url(paperID)) else { return nil }
        return try? decoder.decode(PaperProgress.self, from: data)
    }

    private func read(_ uuidString: String) -> PaperProgress? {
        guard let id = UUID(uuidString: uuidString) else { return nil }
        return read(id)
    }

    private func persist(_ paperID: UUID) {
        guard let progress = progressByPaper[paperID] else { return }
        guard let data = try? encoder.encode(progress) else { return }
        try? data.write(to: url(paperID), options: .atomic)
    }
}
