import Foundation

/// Decides a whole part: one verdict per marking point, then the mark-scheme
/// bookkeeping (dependencies, caps, ceilings) on top.
///
/// The engine's bias is written into its shape: a point is only ever awarded or
/// denied when there is evidence for it, and every other case becomes `unclear` for
/// the student to decide. An assertive wrong zero costs more trust than an abstention.
public struct MarkingEngine {

    public static let version = 1

    public init() {}

    /// Every verdict is `(verdict, awarded, evidence, reason, abstainReason)`.
    private typealias Verdict = (MPVerdict, Int, String?, String?, String?) -> MarkingPointResult

    // MARK: - Entry point

    public func mark(paper: WrittenPaper,
                     question: StructuredQuestion,
                     part: QuestionPart,
                     answer: String,
                     source: MarkingSource = .practice,
                     now: Date = Date(),
                     config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> MarkResult {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let context: Context
        if trimmed.isEmpty {
            context = Context(normalised: "", canonical: "", numbers: [])
        } else {
            let normalised = AnswerNormaliser.normalise(trimmed)
            let canonical = ChemistryLexicon.canonicalise(normalised)
            let numbers = UnitAlgebra.scanNumbers(in: normalised, config: config)
            context = Context(normalised: normalised, canonical: canonical, numbers: numbers)
        }
        let results = decideAll(in: part, context: context, answered: !trimmed.isEmpty, config: config)

        var mark = MarkResult(paperID: paper.id,
                              questionNumber: question.number,
                              partID: part.id,
                              partLabel: part.label,
                              marksAvailable: part.marks,
                              answerText: trimmed,
                              pointResults: results,
                              awarded: 0,
                              awardedBeforeCaps: 0,
                              stats: PartMark.tally(of: results),
                              advice: [],
                              source: source,
                              submittedAt: now,
                              engineVersion: Self.version)
        mark.recomputeTotals()
        mark.advice = Advice.lines(for: part, results: results, stats: mark.stats)
        if let cap = part.maxAwardable, mark.awardedBeforeCaps > cap {
            mark.awarded = cap
            mark.advice.append("This part is capped at \(cap) marks, so \(mark.awardedBeforeCaps) points of credit became \(cap).")
        }
        return mark
    }

    /// Convenience when the caller only has the part.
    public func mark(paper: WrittenPaper, part: QuestionPart, answer: String,
                     source: MarkingSource = .practice,
                     config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> MarkResult? {
        guard let question = paper.questions.first(where: { $0.parts.contains(where: { $0.id == part.id }) })
        else { return nil }
        return mark(paper: paper, question: question, part: part, answer: answer, source: source, config: config)
    }

    // MARK: - Context

    private struct Context {
        var normalised: String
        var canonical: String
        var numbers: [UnitAlgebra.ScannedNumber]

        /// A method mark needs evidence of a calculation, not just a stated answer.
        /// The normaliser folds `=` into the `equil` token, so that is what to look for.
        var hasWorkingSignal: Bool {
            numbers.count >= 2 || normalised.contains("equil")
        }

        /// The number the student is answering with: what they wrote last.
        var finalValue: UnitAlgebra.ScannedNumber? { numbers.last }
    }

    // MARK: - Deciding the points

    /// `answered: false` is not the same question as "did this wording appear".
    /// A point the machine never reads — a drawing, a judgement call — cannot be
    /// judged from an empty text box, because the student may have answered it in
    /// ink that the engine cannot see. Those rows abstain and stay tickable;
    /// worded points are a genuine "nothing was written for this part".
    private func decideAll(in part: QuestionPart, context: Context, answered: Bool = true, config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> [MarkingPointResult] {
        var decided: [UUID: MarkingPointResult] = [:]
        var ordered: [MarkingPointResult] = []

        for mp in part.markingPoints {
            var result: MarkingPointResult
            if !answered && mp.gradingMode == .automatic {
                result = empty(mp)
            } else {
                result = decide(mp, part: part, context: context, decided: decided, config: config)
            }

            // "A1 void unless M1 earned": enforced after the point has been judged
            // on its own wording, because the dependency is the scheme's claim.
            if let blocker = unmetDependency(of: mp, decided: decided) {
                if result.verdict == .earned || result.verdict == .selfAssessed {
                    result.verdict = .notEarned
                    result.awarded = 0
                    result.reason = "Needs \(blocker.code) first, and \(blocker.code) was not earned."
                }
            }

            if let cap = mp.maxTimeAwardable, result.awarded > cap {
                result.awarded = cap
                result.reason = (result.reason.map { $0 + " " } ?? "") + "Capped at \(cap) by the scheme."
            }

            decided[mp.id] = result
            ordered.append(result)
        }
        return ordered
    }

    private func unmetDependency(of mp: MarkingPoint, decided: [UUID: MarkingPointResult]) -> MarkingPointResult? {
        for parent in mp.dependsOn {
            guard let p = decided[parent] else { continue }
            if p.verdict == .notEarned || p.verdict == .notAttempted { return p }
        }
        return nil
    }

    /// A parent the machine could not verify leaves its child unverifiable too.
    private func unclearDependency(of mp: MarkingPoint, decided: [UUID: MarkingPointResult]) -> MarkingPointResult? {
        for parent in mp.dependsOn {
            if let p = decided[parent], p.verdict == .unclear { return p }
        }
        return nil
    }

    private func makeResult(_ mp: MarkingPoint) -> Verdict {
        { verdict, awarded, evidence, reason, abstain in
            MarkingPointResult(markingPointID: mp.id, code: mp.code, statement: mp.statement.displayable,
                               marks: mp.marks, awarded: awarded, verdict: verdict,
                               topic: mp.topic, gradingMode: mp.gradingMode,
                               evidence: evidence?.displayable, reason: reason?.displayable,
                               abstainReason: abstain?.displayable, msRowText: mp.msRowText, notes: mp.notes)
        }
    }

    private func decide(_ mp: MarkingPoint, part: QuestionPart, context: Context,
                        decided: [UUID: MarkingPointResult], config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> MarkingPointResult {
        let result = makeResult(mp)

        switch mp.gradingMode {
        case .diagram:
            return result(.unclear, 0, nil, nil,
                          "Drawn answers can't be marked automatically. Compare with the scheme's diagram and decide.")
        case .selfAssess:
            return result(.unclear, 0, nil, nil, mp.notes ?? "This point needs your judgement — the machine abstains.")
        case .automatic:
            break
        }

        if let parent = unclearDependency(of: mp, decided: decided) {
            return result(.unclear, 0, nil, nil, "Can't check until \(parent.code) is decided.")
        }

        // The scheme's own exclusions first: "NOT ionic" voids a mark even when the
        // rest of the sentence matches.
        for reject in mp.rejects {
            let stripped = PhraseMatcher.stripLeadingNegation(reject)
            if case .matched(let evidence, _) = PhraseMatcher.match(phrase: stripped, ignores: [], in: context.canonical) {
                return result(.notEarned, 0, evidence, "The scheme excludes this: \(reject).", nil)
            }
        }

        if part.numericTarget != nil, isNumericPoint(mp, part: part, config: config) {
            return decideNumeric(mp, part: part, context: context, result: result, config: config)
        }
        return decidePhrase(mp, context: context, result: result)
    }

    // MARK: - Phrase points

    private func decidePhrase(_ mp: MarkingPoint, context: Context, result: Verdict) -> MarkingPointResult {
        let clauses = ([mp.statement] + mp.accepts)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !clauses.isEmpty else {
            return result(.unclear, 0, nil, nil, "The scheme gives no wording for this mark.")
        }

        let matches = clauses.map {
            PhraseMatcher.match(phrase: $0, ignores: mp.ignores, in: context.canonical)
        }

        let earnedMatch = matches.first { if case .matched = $0 { return true }; return false }
        let earnedCount = matches.filter { if case .matched = $0 { return true }; return false }.count

        if let matched = earnedMatch, case .matched(let evidence, _) = matched {
            if mp.requiresAll {
                if earnedCount == matches.count { return result(.earned, mp.marks, evidence, nil, nil) }
            } else {
                return result(.earned, mp.marks, evidence, nil, nil)
            }
        }

        // Contradiction is an instructive zero: "no white precipitate" where one was
        // wanted is a thing the student should be told about, not left blank.
        for match in matches where match.isContradicted {
            if case .contradicted(let clause) = match {
                return result(.notEarned, 0, clause, "You wrote the opposite of what the scheme asks for.", nil)
            }
        }

        var bestFound: [String] = []
        var bestMissing: [String] = []
        let sawAnyMatch = mp.requiresAll && earnedCount > 0
        for match in matches {
            if case .partial(let found, let missing) = match, found.count > bestFound.count {
                bestFound = found
                bestMissing = missing
            }
        }
        if !bestFound.isEmpty {
            return result(.unclear, 0, bestFound.joined(separator: " "), nil,
                          "Part of this is here — found “\(bestFound.joined(separator: ", "))” but the scheme also wants “\(bestMissing.joined(separator: ", "))”. Tick it yourself.")
        }
        if sawAnyMatch {
            return result(.unclear, 0, nil, nil,
                          "Some of what this point asks for is present but not all of it, and it wants them together.")
        }

        // Requires-all clauses that were wholly absent still read as a real zero.
        return result(.notEarned, 0, nil, "Nothing in your answer matches this point.", nil)
    }

    // MARK: - Numeric points

    private func isNumericPoint(_ mp: MarkingPoint, part: QuestionPart, config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> Bool {
        if part.numericTarget == nil { return false }
        let code = mp.code.uppercased()
        for prefix in config.numericRowPrefixes where code.hasPrefix(prefix) { return true }
        let s = mp.statement.lowercased()
        return s.contains("value") || s.contains("calculate") || s.contains("answer is")
    }

    private func decideNumeric(_ mp: MarkingPoint, part: QuestionPart, context: Context,
                               result: Verdict, config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> MarkingPointResult {
        guard let target = part.numericTarget else {
            return decidePhrase(mp, context: context, result: result)
        }
        let code = mp.code.uppercased()
        let isMethodMark = config.methodMarkPrefixes.contains { code.hasPrefix($0) }

        if isMethodMark {
            // A visible calculation is the evidence Cambridge wants for a method mark;
            // the scheme's own wording is only consulted when nothing was worked.
            if config.methodMarkRequiresWorking {
                if context.hasWorkingSignal {
                    return result(.earned, mp.marks, nil, "Working shown.", nil)
                }
            } else {
                // Method mark does not require working - check the marking point's wording
                if PhraseMatcher.requiredWords(phrase: mp.statement, ignores: mp.ignores).count >= 2 {
                    let phrase = decidePhrase(mp, context: context, result: result)
                    if phrase.verdict == .earned { return phrase }
                }
                // No working required, but still need some match
                let phrase = decidePhrase(mp, context: context, result: result)
                if phrase.verdict == .earned { return phrase }
                return result(.notEarned, 0, nil,
                              "No method is visible on the page — a correct answer with no working does not earn the method mark.", nil)
            }
            if PhraseMatcher.requiredWords(phrase: mp.statement, ignores: mp.ignores).count >= 2 {
                let phrase = decidePhrase(mp, context: context, result: result)
                if phrase.verdict == .earned { return phrase }
            }
            return result(.notEarned, 0, nil,
                          "No method is visible on the page — a correct answer with no working does not earn the method mark.", nil)
        }

        guard let candidate = context.finalValue else {
            return result(.notEarned, 0, nil, "No numerical value in your answer.", nil)
        }
        guard valueMatches(candidate.value, target: target) else {
            if config.ecfEnabled && mp.ecfAllowed {
                return result(.unclear, 0, candidate.literal, nil,
                              "Your value (\(candidate.literal)) is not the scheme's (\(trimmed(target.value))). The row says allow ecf — if your method was right, this mark is yours.")
            }
            return result(.notEarned, 0, candidate.literal,
                          "Value was \(candidate.literal); the scheme's answer is \(trimmed(target.value)).", nil)
        }

        switch unitOutcome(candidate: candidate, target: target, part: part, config: config) {
        case .earned(let evidence):
            if config.significantFiguresRequired, let minSF = target.minSigFigs, candidate.significantFigures < minSF {
                return result(.notEarned, 0, candidate.literal,
                              "Right value, wrong precision: you gave \(candidate.significantFigures) significant figures, the scheme asks for \(minSF).", nil)
            }
            return result(.earned, mp.marks, evidence, nil, nil)
        case .notEarned(let reason, let evidence):
            return result(.notEarned, 0, evidence, reason, nil)
        case .unclear(let why):
            return result(.unclear, 0, candidate.literal, nil, why)
        }
    }

    private enum UnitOutcome {
        case earned(evidence: String?)
        case notEarned(reason: String, evidence: String?)
        case unclear(String)
    }

    private func unitOutcome(candidate: UnitAlgebra.ScannedNumber,
                             target: NumericExpectation,
                             part: QuestionPart,
                             config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> UnitOutcome {
        let expected = expectedRaw(part: part, target: target, config: config)
        let expectsNoUnit = expected == nil || (target.unitDimension.isEmpty || target.unitDimension == "none")

        guard let found = candidate.unit else {
            if expectsNoUnit { return .earned(evidence: candidate.literal) }
            return .notEarned(reason: "No unit given — the scheme wants \(expected ?? "a unit").",
                              evidence: candidate.literal)
        }

        switch UnitAlgebra.compare(found: found, expected: expected, config: config) {
        case .equal:
            return .earned(evidence: "\(candidate.literal) \(found)")
        case .scaled(let factor):
            if abs(factor - 1) < 1e-9 { return .earned(evidence: candidate.literal) }
            return .notEarned(reason: "Same quantity, wrong size of unit — off by a factor of \(trimmed(factor)).",
                              evidence: "\(candidate.literal) \(found)")
        case .different:
            return .notEarned(reason: "Wrong unit — “\(found)” isn’t \(expected.map { "“\($0)”" } ?? "the unit the scheme asks for").",
                              evidence: "\(candidate.literal) \(found)")
        case .indeterminate:
            return .unclear("The unit you wrote (“\(found)” isn't one the machine recognises, so it can't judge it. Check it against the row below.")
        }
    }

    /// A unit string beats a dimension name: the algebra works on what a student writes.
    private func expectedRaw(part: QuestionPart, target: NumericExpectation, config: SubjectConfig = ChemistrySubjectConfig.shared.config) -> String? {
        if let unit = part.expectedUnit, UnitAlgebra.parse(unit, config: config) != nil { return unit }
        let dim = target.unitDimension
        if dim.isEmpty || dim == "none" { return nil }
        return dim
    }

    private func valueMatches(_ value: Double, target: NumericExpectation) -> Bool {
        switch target.tolerance {
        case .percent(let p):
            let scale = max(abs(target.value), 1e-12)
            return abs(value - target.value) / scale * 100 <= p
        case .absolute(let a):
            return abs(value - target.value) <= a
        case .significantFigures(let sf):
            return rounded(value, to: sf) == rounded(target.value, to: sf)
        }
    }

    private func rounded(_ value: Double, to sf: Int) -> Double {
        guard value != 0 else { return 0 }
        let magnitude = floor(log10(abs(value)))
        let factor = pow(10.0, Double(sf) - 1 - magnitude)
        return (value * factor).rounded() / factor
    }

    private func trimmed(_ d: Double) -> String {
        if d == d.rounded(), abs(d) < 1e15 { return String(Int(d)) }
        return String(format: "%.4g", d)
    }

    // MARK: - Empty answer

    private func empty(_ mp: MarkingPoint) -> MarkingPointResult {
        MarkingPointResult(markingPointID: mp.id, code: mp.code, statement: mp.statement,
                           marks: mp.marks, awarded: 0, verdict: .notAttempted,
                           topic: mp.topic, gradingMode: mp.gradingMode,
                           reason: "Nothing was written for this part.",
                           msRowText: mp.msRowText, notes: mp.notes)
    }
}

extension ClauseMatch {
    var isContradicted: Bool {
        if case .contradicted = self { return true }
        return false
    }
}

extension String {
    /// Canonical tokens are the engine's internal vocabulary; the mark sheet shows
    /// plain text.
    fileprivate var displayable: String {
        var out = self
        while let start = out.firstIndex(of: "["),
              let end = out.firstIndex(of: "]"), end > start {
            let inner = out[out.index(after: start)..<end]
            out.replaceSubrange(start...end, with: inner.replacingOccurrences(of: "_", with: " "))
        }
        return out
    }
}
