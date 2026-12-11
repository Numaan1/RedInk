import Foundation
import RedInkCore
import RedInkDesk

/// What the marker saw, what the scheme asked for, and where the two met.
///
/// This is the answer to "why did it score my handwriting like that?". A normal mark
/// sheet reports verdicts; a trace reports the pipeline behind them — the slices the
/// page was cut into, what each line came back as and how sure the recogniser was,
/// the text after normalising and canonicalising, and then, for every marking point,
/// which words the matcher required and which of them it found in which clause.
///
/// The comparison is re-run here with the same public calls the engine makes, so the
/// trace can show every wording the scheme offered rather than only the one that won.
/// The verdict rows come from the engine's own result, so where the two disagree the
/// trace is lying and worth fixing.
struct DebugTrace: Identifiable {
    let id = UUID()
    let title: String
    let markedAt: Date

    /// The last read of this part's ink, if there was one. nil means the answer was
    /// typed or dictated and never went through the recogniser.
    let reading: HandwritingReader.Reading?
    /// Set when there was ink but the recogniser committed to nothing.
    let readFailure: String?

    let answerUsed: String
    let normalised: String
    let canonical: String
    let tokens: [String]
    let clauses: [String]
    let points: [PointTrace]
    let result: MarkResult

    struct PointTrace: Identifiable {
        let id: UUID
        let code: String
        let marks: Int
        let statement: String
        let accepts: [String]
        let ignores: [String]
        let msRowText: String?
        let notes: String?
        let path: String
        let tries: [Try]
        let verdict: MPVerdict
        let awarded: Int
        let evidence: String?
        let reason: String?
        let abstainReason: String?

        /// One wording the scheme offered — the statement itself, or one of its
        /// "accept" alternatives — and what the matcher made of it.
        struct Try: Identifiable {
            let id = UUID()
            let wording: String
            let isStatement: Bool
            let outcome: Outcome
            let required: [String]
            let found: [String]
            let missing: [String]
            let clause: String?

            enum Outcome: String {
                case earned = "matches"
                case partial = "part of it"
                case opposed = "the opposite"
                case absent = "nothing"
            }
        }
    }
}

enum DebugTraceBuilder {

    static func build(_ context: PartContext,
                      answer: String,
                      reading: HandwritingReader.Reading?,
                      readFailure: String?,
                      result: MarkResult) -> DebugTrace {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalised = trimmed.isEmpty ? "" : AnswerNormaliser.normalise(trimmed)
        let canonical = trimmed.isEmpty ? "" : ChemistryLexicon.canonicalise(normalised)

        let points = context.part.markingPoints.map { mp in
            let row = result.pointResults.first(where: { $0.markingPointID == mp.id })
            let wordings = ([mp.statement] + mp.accepts)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            return DebugTrace.PointTrace(
                id: mp.id,
                code: mp.code,
                marks: mp.marks,
                statement: mp.statement,
                accepts: mp.accepts,
                ignores: mp.ignores,
                msRowText: mp.msRowText ?? row?.msRowText,
                notes: mp.notes ?? row?.notes,
                path: enginePath(for: mp, part: context.part),
                tries: wordings.map { tryMatch($0, isStatement: $0 == mp.statement,
                                               ignores: mp.ignores, canonical: canonical) },
                verdict: row?.verdict ?? .unclear,
                awarded: row?.awarded ?? 0,
                evidence: row?.evidence,
                reason: row?.reason,
                abstainReason: row?.abstainReason
            )
        }

        return DebugTrace(title: "Q\(context.question.number)\(context.part.label)",
                          markedAt: result.submittedAt,
                          reading: reading,
                          readFailure: readFailure,
                          answerUsed: trimmed,
                          normalised: normalised,
                          canonical: canonical,
                          tokens: ChemistryLexicon.tokenLabels(canonical),
                          clauses: canonical.isEmpty ? [] : PhraseMatcher.clauses(of: canonical),
                          points: points,
                          result: result)
    }

    private static func tryMatch(_ wording: String, isStatement: Bool,
                                 ignores: [String], canonical: String) -> DebugTrace.PointTrace.Try {
        let required = PhraseMatcher.requiredWords(phrase: wording, ignores: ignores)
        let match = PhraseMatcher.match(phrase: wording, ignores: ignores, in: canonical)

        switch match {
        case .matched(let evidence, _):
            return .init(wording: wording, isStatement: isStatement, outcome: .earned,
                         required: required, found: required, missing: [], clause: evidence)
        case .contradicted(let clause):
            return .init(wording: wording, isStatement: isStatement, outcome: .opposed,
                         required: required, found: [], missing: required, clause: clause)
        case .partial(let found, let missing):
            return .init(wording: wording, isStatement: isStatement, outcome: .partial,
                         required: required, found: found, missing: missing, clause: nil)
        case .absent:
            return .init(wording: wording, isStatement: isStatement, outcome: .absent,
                         required: required, found: [], missing: required, clause: nil)
        }
    }

    /// Which branch `MarkingEngine` takes for this point, so a reader knows whether
    /// the phrase rows below are what actually decided the mark or just a rehearsal.
    private static func enginePath(for mp: MarkingPoint, part: QuestionPart) -> String {
        switch mp.gradingMode {
        case .diagram: return "diagram — the machine abstains"
        case .selfAssess: return "self-assess — the machine abstains"
        case .automatic: break
        }
        guard part.numericTarget != nil else { return "phrase match" }
        let code = mp.code.uppercased()
        if code.hasPrefix("M") || code.hasPrefix("A") { return "numeric — \(code) row" }
        let s = mp.statement.lowercased()
        if s.contains("value") || s.contains("calculate") || s.contains("answer is") {
            return "numeric — value"
        }
        return "phrase match"
    }
}
