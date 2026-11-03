import Foundation

/// Turning a pattern of verdicts into something a teacher would say.
///
/// Advice is generated from rules over the results, never from a model, so it can
/// be tested on this machine and so a sentence can be traced back to the two verdicts
/// that produced it.
public enum Advice {

    public static func lines(for part: QuestionPart,
                             results: [MarkingPointResult],
                             stats: PartMark) -> [String] {
        var out: [String] = []

        let missed = results.filter { $0.verdict == .notEarned }
        let earned = results.filter { $0.verdict == .earned }
        let unclear = results.filter { $0.verdict == .unclear }

        // A right number with a wrong or absent unit is the single most common
        // avoidable loss in Papers 2 and 4.
        if part.numericTarget != nil, missed.contains(where: isUnitOnlyFailure) {
            out.append("Your calculation was right and the unit was not — write the unit on every final answer.")
        } else if part.numericTarget != nil, missed.contains(where: isUnitPoint),
                  earned.contains(where: isAccuracyPoint) {
            out.append("The value earned its mark but a unit mark was lost — check the unit against the row below.")
        }

        // Method earned, accuracy lost: usually rounding or a keying slip.
        if earned.contains(where: { isMethodPoint($0) }),
           missed.contains(where: { isAccuracyPoint($0) }) {
            if let sf = part.numericTarget?.minSigFigs {
                out.append("The method was right and the final value was not — re-run it without rounding half-way and quote to \(sf) significant figures.")
            } else {
                out.append("The method was right and the final value was not — re-run it without rounding half-way.")
            }
        }

        // Accuracy earned, method absent: the classic 1/2 on a calculation.
        if missed.contains(where: { isMethodPoint($0) }),
           earned.contains(where: { isAccuracyPoint($0) }) {
            out.append("You gave the correct answer with no visible method — Cambridge only awards the method mark if the working is on the page.")
        }

        if missed.filter({ $0.gradingMode == .automatic && $0.code.hasPrefix("A") }).count >= 2,
           part.answerKind == .plan || results.contains(where: { $0.topic == .planningEvaluation }) {
            out.append("In planning and analysis questions you are stating what to do but not what to measure, or with what.")
        }

        let suitabilityMisses = missed.filter { $0.topic == .planningEvaluation || $0.topic == .riskAssessment }
        if suitabilityMisses.count >= 2 {
            out.append("Suitability marks need a reason: name the control variable, or say what the choice of apparatus prevents.")
        }

        // A large abstention rate is a signal about the answer, not the student.
        let totalPoints = max(1, results.count)
        if unclear.count >= 2 && Double(unclear.count) / Double(totalPoints) >= 0.4 {
            out.append("The machine could not verify most of this. Tick each row against the scheme below and treat the score as unproven, not low.")
        }

        if stats.verifiedPossible == 0 && !unclear.isEmpty {
            out.append("Nothing here could be checked automatically, so this part is self-marked only.")
        }

        if part.answerKind == .drawing || results.contains(where: { $0.gradingMode == .diagram }) {
            out.append("Drawn answers are marked by you against the scheme's own diagram — compare bonds, charges and lone pairs, not the overall shape.")
        }

        if stats.displayedEarned == stats.verifiedPossible + stats.selfPossible && stats.selfPossible + stats.verifiedPossible > 0 {
            out.append("Full marks on this part.")
        }

        if !missed.isEmpty {
            let topic = part.topic
            if topic != .unknown {
                out.append("Go back to \(topic.title) before the next paper like this one.")
            }
        }

        return dedupe(out)
    }

    // MARK: - Point classification

    /// Mark-scheme convention: M rows are method, A rows are accuracy. A unit mark is
    /// recognised by the engine's own reason, because the scheme's row rarely uses the
    /// word "unit" while the verdict always says which part of the answer failed.
    private static func isMethodPoint(_ r: MarkingPointResult) -> Bool {
        r.code.hasPrefix("M") || r.statement.lowercased().contains("working")
    }

    private static func isAccuracyPoint(_ r: MarkingPointResult) -> Bool {
        r.code.hasPrefix("A") && !isUnitPoint(r)
    }

    private static func isUnitPoint(_ r: MarkingPointResult) -> Bool {
        let text = (r.statement + " " + (r.reason ?? "")).lowercased()
        return text.contains("unit") || r.code.contains("U")
    }

    /// The value matched and only the unit failed — the engine's own reason says so.
    private static func isUnitOnlyFailure(_ r: MarkingPointResult) -> Bool {
        guard r.verdict == .notEarned, let reason = r.reason?.lowercased() else { return false }
        return reason.contains("unit") && !reason.contains("value was")
    }

    private static func dedupe(_ lines: [String]) -> [String] {
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }
    }
}
