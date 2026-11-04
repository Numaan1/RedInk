import Foundation
import Observation
import RedInkCore

/// A paper as the desk holds it: the marked content plus where it came from.
package struct LoadedPaper: Identifiable, Hashable {
    package let paper: WrittenPaper
    package let url: URL
    package var issues: [PaperIssue]

    package var id: UUID { paper.id }

    package var isTrustworthy: Bool { !PaperValidator.hasErrors(issues) }
    package var errors: [PaperIssue] { issues.filter { $0.severity == .error } }
    package var warnings: [PaperIssue] { issues.filter { $0.severity == .warning } }
}

/// Papers the app refused to read, kept so the user can fix the file instead of
/// losing it.
package struct QuarantinedPaper: Identifiable, Hashable {
    package var id: String { name }
    package let name: String
    package let url: URL
    package let reason: String
}

@Observable
package final class PaperStore {
    package private(set) var papers: [LoadedPaper] = []
    package private(set) var quarantined: [QuarantinedPaper] = []
    package private(set) var lastRefreshError: String?

    private let decoder = JSONDecoder()

    package init() {}

    package func refresh() {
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

    /// A fresh install must never open onto an empty shelf — and a demo paper that
    /// ships corrected must not stay pinned to the copy the first launch wrote,
    /// because a bundled file is the one the student is not offered a way to delete.
    private func seedBundledPaperIfNeeded() {
        let target = DeskPaths.file("demo_paper.json", in: DeskPaths.papers)
        guard let source = resourceBundle.url(forResource: "demo_paper", withExtension: "json",
                                              subdirectory: nil) ?? resourceBundle.url(forResource: "demo_paper", withExtension: "json"),
              let data = try? Data(contentsOf: source) else { return }
        if let installed = try? Data(contentsOf: target), installed == data { return }
        try? data.write(to: target, options: .atomic)
    }

    package func importPaper(from source: URL) -> String? {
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

    /// Removes the file from the shelf. What was marked stays on the desk: a saved
    /// sitting is the student's work, not a copy of the paper.
    package func delete(_ paper: LoadedPaper) {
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
