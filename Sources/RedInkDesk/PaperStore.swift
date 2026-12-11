import Foundation
import Observation
import RedInkCore

/// A paper as the desk holds it: the marked content plus where it came from.
public struct LoadedPaper: Identifiable, Hashable {
    public let paper: WrittenPaper
    public let url: URL
    public var issues: [PaperIssue]

    public var id: UUID { paper.id }

    public var isTrustworthy: Bool { !PaperValidator.hasErrors(issues) }
    public var errors: [PaperIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [PaperIssue] { issues.filter { $0.severity == .warning } }
}

/// Papers the app refused to read, kept so the user can fix the file instead of
/// losing it.
public struct QuarantinedPaper: Identifiable, Hashable {
    public var id: String { name }
    public let name: String
    public let url: URL
    public let reason: String
}

@Observable
public final class PaperStore {
    public private(set) var papers: [LoadedPaper] = []
    public private(set) var quarantined: [QuarantinedPaper] = []
    public private(set) var lastRefreshError: String?

    private let decoder = JSONDecoder()

    public init() {}

    public func refresh() {
        DeskPaths.ensureFolders()
        seedBundledPaperIfNeeded()

        var loaded: [LoadedPaper] = []
        var rejected: [QuarantinedPaper] = []

        let names = (try? FileManager.default.contentsOfDirectory(atPath: DeskPaths.papers.path)) ?? []
        for name in names.sorted() where name.hasSuffix(".json") {
            let url = DeskPaths.file(name, in: DeskPaths.papers)
            do {
                let data = try Data(contentsOf: url)
                let paper = try decoder.decode(WrittenPaper.self, from: data)
                loaded.append(LoadedPaper(paper: paper, url: url, issues: PaperValidator.validate(paper)))
            } catch {
                rejected.append(QuarantinedPaper(name: name, url: url, reason: describe(error)))
            }
        }

        papers = loaded.sorted { $0.paper.title.localizedCaseInsensitiveCompare($1.paper.title) == .orderedAscending }
        quarantined = rejected
        lastRefreshError = rejected.isEmpty ? nil : "\(rejected.count) file(s) could not be read"
    }

    /// A fresh install must never open onto an empty shelf — and a bundled file
    /// that ships corrected must not stay pinned to the copy the first launch
    /// wrote, because a bundled paper is the one the student is not offered a
    /// way to delete. The printed question papers ride along too: crops render
    /// from the copy in Assets.
    private func seedBundledPaperIfNeeded() {
        let bundled = (try? resourceBundle.urls(forResourcesWithExtension: "json",
                                                subdirectory: nil)) ?? []
        for source in bundled {
            let target = DeskPaths.file(source.lastPathComponent, in: DeskPaths.papers)
            guard let data = try? Data(contentsOf: source) else { continue }
            if let installed = try? Data(contentsOf: target), installed == data { continue }
            try? data.write(to: target, options: .atomic)
        }

        for source in (try? resourceBundle.urls(forResourcesWithExtension: "pdf",
                                                subdirectory: nil)) ?? [] {
            let target = DeskPaths.file(source.lastPathComponent, in: DeskPaths.assets)
            guard !FileManager.default.fileExists(atPath: target.path),
                  (try? FileManager.default.copyItem(at: source, to: target)) != nil else { continue }
        }
    }

    public func importPaper(from source: URL) -> String? {
        DeskPaths.ensureFolders()
        #if canImport(Darwin)
        // Files the student picks in the importer arrive permission-gated; on the
        // host runner there is no gate, so the call is only made where it exists.
        guard source.startAccessingSecurityScopedResource() else {
            return "That file is outside the app's reach. Copy it into Files first."
        }
        defer { source.stopAccessingSecurityScopedResource() }
        #endif

        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            return "Could not read \(source.lastPathComponent): \(error.localizedDescription)"
        }

        let paper: WrittenPaper
        do {
            paper = try decoder.decode(WrittenPaper.self, from: data)
        } catch {
            return "\(source.lastPathComponent) is not a mark-scheme file this version can read — \(describe(error))"
        }

        let issues = PaperValidator.validate(paper)
        let name = source.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: " ", with: "-") + ".json"
        let destination = DeskPaths.file(name, in: DeskPaths.papers)
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            return "Could not store \(name): \(error.localizedDescription)"
        }

        refresh()
        if PaperValidator.hasErrors(issues) {
            return "Added \(paper.title) with \(issues.filter { $0.severity == .error }.count) problem(s) — read them before you trust the marks."
        }
        return "Added \(paper.title) — \(paper.questions.count) questions, \(paper.totalMarks) marks."
    }

    /// A paper the importer assembled from a question paper and its mark scheme:
    /// encode it, file it, and let the validator's verdict show on the shelf.
    @discardableResult
    public func importAssembled(_ paper: WrittenPaper) -> String? {
        DeskPaths.ensureFolders()
        let data: Data
        do {
            data = try JSONEncoder().encode(paper)
        } catch {
            return "\(paper.title) could not be written out: \(error.localizedDescription)"
        }
        let destination = DeskPaths.file(Self.slug(paper.title) + ".json", in: DeskPaths.papers)
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            return "Could not store \(paper.title): \(error.localizedDescription)"
        }
        refresh()

        let issues = PaperValidator.validate(paper)
        if PaperValidator.hasErrors(issues) {
            return "Added \(paper.title) with \(issues.filter { $0.severity == .error }.count) problem(s) — read them before you trust the marks."
        }
        return "Added \(paper.title) — \(paper.questions.count) questions, \(paper.totalMarks) marks."
    }

    static func slug(_ title: String) -> String {
        let kept = title.map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let collapsed = String(kept).replacingOccurrences(of: "-{2,}", with: "-", options: .regularExpression)
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "paper" : trimmed
    }

    /// Removes the file from the shelf. What was marked stays on the desk: a saved
    /// sitting is the student's work, not a copy of the paper.
    public func delete(_ paper: LoadedPaper) {
        try? FileManager.default.removeItem(at: paper.url)
        refresh()
    }

    private func describe(_ error: Error) -> String {
        if let decoding = error as? DecodingError {
            switch decoding {
            case .keyNotFound(let key, let context):
                return "no \"\(key.stringValue)\" where \(context.codingPath.map(\.stringValue).joined(separator: " › "))"
            case .typeMismatch(_, let context):
                return "\(context.codingPath.map(\.stringValue).joined(separator: " › ")): \(context.debugDescription)"
            case .dataCorrupted(let context):
                return context.debugDescription
            default:
                return decoding.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
