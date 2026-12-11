import Foundation

/// A problem with an authored paper. Issues are separated from crashes because a
/// paper with one bad row should still be readable — the app quarantines the
/// decision, not the file.
public struct PaperIssue: Hashable, Sendable {
    public enum Severity: String, Sendable {
        /// The paper cannot be marked fairly; the app must say so rather than guess.
        case error
        /// Markable, but the author should look at it.
        case warning
    }

    public var severity: Severity
    public var location: String
    public var message: String

    public init(severity: Severity, location: String, message: String) {
        self.severity = severity
        self.location = location
        self.message = message
    }

    public var description: String { "\(severity.rawValue.uppercased()) \(location): \(message)" }
}

/// The invariants an authored paper has to satisfy before it is allowed to mark anyone.
///
/// The load-bearing one is the mark sum: if the marking points of a part do not add
/// up to the printed `[N]`, then either a row was dropped in extraction or a point was
/// invented from a header. Both are silent in the JSON and loud on a student's score.
public enum PaperValidator {

    public static func validate(_ paper: WrittenPaper) -> [PaperIssue] {
        var issues: [PaperIssue] = []

        if paper.questions.isEmpty {
            issues.append(PaperIssue(severity: .error, location: paper.title, message: "the paper has no questions"))
        }

        var seenLabels: Set<String> = []
        for question in paper.questions {
            if question.number == 0 {
                issues.append(PaperIssue(severity: .warning, location: question.text, message: "question number is unset"))
            }
            if question.parts.isEmpty {
                issues.append(PaperIssue(severity: .error, location: "Q\(question.number)", message: "question has no parts"))
            }
            for part in question.parts {
                issues.append(contentsOf: validate(part, paper: paper.title, question: question.number, seenLabels: &seenLabels))
            }
        }
        return issues
    }

    public static func validate(_ part: QuestionPart, paper paperTitle: String = "", question: Int = 0,
                                seenLabels: inout Set<String>) -> [PaperIssue] {
        var issues: [PaperIssue] = []
        let where_ = "\(paperTitle.isEmpty ? "paper" : paperTitle) Q\(question)\(part.label)"

        if !seenLabels.insert(where_).inserted {
            issues.append(PaperIssue(severity: .warning, location: where_, message: "duplicate part label"))
        }

        if part.marks <= 0 {
            issues.append(PaperIssue(severity: .error, location: where_, message: "printed marks must be greater than zero"))
        }

        if part.markingPoints.isEmpty {
            issues.append(PaperIssue(severity: .error, location: where_, message: "no marking points — nothing can be reported back"))
        }

        let sum = part.markingPoints.reduce(0) { $0 + $1.marks }
        // A capped row ("any four from:") legitimately carries more points
        // than marks — the cap governs what a candidate may earn.
        let capped = part.maxAwardable != nil && sum >= part.marks
        if sum != part.marks && !capped {
            issues.append(PaperIssue(severity: .error, location: where_,
                                     message: "marking points total \(sum) but the paper prints [\(part.marks)]"))
        }

        if let cap = part.maxAwardable, cap > part.marks {
            issues.append(PaperIssue(severity: .warning, location: where_,
                                     message: "MAX \(cap) exceeds the part's own \(part.marks) marks"))
        }

        var ids = Set<UUID>()
        var codes: [String] = []
        for mp in part.markingPoints {
            if ids.contains(mp.id) {
                issues.append(PaperIssue(severity: .error, location: "\(where_) \(mp.code)", message: "duplicate marking point id"))
            }
            ids.insert(mp.id)
            if codes.contains(mp.code) {
                issues.append(PaperIssue(severity: .warning, location: "\(where_) \(mp.code)",
                                         message: "two rows share the code \(mp.code); the mark sheet will not distinguish them"))
            }
            codes.append(mp.code)

            if mp.marks <= 0 {
                issues.append(PaperIssue(severity: .error, location: "\(where_) \(mp.code)", message: "a mark worth zero"))
            }
            if mp.topic == .unknown {
                issues.append(PaperIssue(severity: .warning, location: "\(where_) \(mp.code)",
                                         message: "untagged topic — it will not appear in revision advice"))
            }
            // An automatic point with no wording can only ever abstain, so saying so
            // here is cheaper than a wall of "?" rows on the device.
            if mp.gradingMode == .automatic,
               PhraseMatcher.requiredWords(phrase: mp.statement, ignores: mp.ignores).isEmpty,
               mp.accepts.allSatisfy({ PhraseMatcher.requiredWords(phrase: $0, ignores: mp.ignores).isEmpty }) {
                issues.append(PaperIssue(severity: .warning, location: "\(where_) \(mp.code)",
                                         message: "automatic point with no checkable wording — prefer selfAssess"))
            }
            for parent in mp.dependsOn where !part.markingPoints.contains(where: { $0.id == parent }) {
                issues.append(PaperIssue(severity: .error, location: "\(where_) \(mp.code)",
                                         message: "dependsOn an id that is not in this part"))
            }
            for parent in mp.dependsOn {
                if let index = part.markingPoints.firstIndex(where: { $0.id == parent }), index >= part.markingPoints.firstIndex(where: { $0.id == mp.id })! {
                    issues.append(PaperIssue(severity: .warning, location: "\(where_) \(mp.code)",
                                             message: "depends on a point that comes later; dependencies are applied in order"))
                }
            }
        }

        if part.answerKind == .numeric, part.numericTarget == nil {
            issues.append(PaperIssue(severity: .warning, location: where_, message: "numeric part with no expectation to compare to"))
        }
        if let target = part.numericTarget {
            if target.unitDimension != "none", UnitAlgebra.parse(part.expectedUnit ?? target.unitDimension) == nil {
                issues.append(PaperIssue(severity: .warning, location: where_,
                                         message: "unit \"\(part.expectedUnit ?? target.unitDimension)\" is not one the algebra recognises; values in this part will come back unclear"))
            }
        }
        if part.answerKind == .drawing {
            let auto = part.markingPoints.filter { $0.gradingMode == .automatic }
            if !auto.isEmpty {
                issues.append(PaperIssue(severity: .error, location: where_,
                                         message: "\(auto.count) automatic point(s) on a drawn part — text matching cannot see a diagram"))
            }
        }
        return issues
    }

    public static func hasErrors(_ issues: [PaperIssue]) -> Bool {
        issues.contains { $0.severity == .error }
    }

    /// The message a loaded paper shows when it cannot be trusted.
    public static func report(_ issues: [PaperIssue]) -> String {
        issues.map(\.description).joined(separator: "\n")
    }
}
