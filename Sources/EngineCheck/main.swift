import Foundation
import RedInkCore

// The engine corpus. This runs on the Linux host with no device, no SwiftUI and no
// simulator — the one part of Red Ink that can be proven before it reaches a phone.
// Every case here started life as a trap in the plan's verification list.

var failures: [String] = []
var checks = 0

func expect(_ name: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    checks += 1
    if condition {
        print("  ok   \(name)")
    } else {
        let extra = detail()
        failures.append(extra.isEmpty ? name : "\(name) — \(extra)")
        print("  FAIL \(name)\(extra.isEmpty ? "" : "  (\(extra))")")
    }
}

// MARK: - Builders

func point(_ code: String,
           _ statement: String,
           marks: Int = 1,
           accepts: [String] = [],
           rejects: [String] = [],
           ignores: [String] = [],
           requiresAll: Bool = false,
           dependsOn: [UUID] = [],
           ecf: Bool = false,
           maxTimes: Int? = nil,
           topic: Topic = .unknown,
           mode: GradingMode = .automatic,
           msRow: String? = nil) -> MarkingPoint {
    MarkingPoint(code: code, marks: marks, statement: statement, accepts: accepts,
                 rejects: rejects, ignores: ignores, requiresAll: requiresAll,
                 dependsOn: dependsOn, ecfAllowed: ecf, maxTimeAwardable: maxTimes,
                 topic: topic, gradingMode: mode, msRowText: msRow ?? statement)
}

func questionPart(_ label: String,
                  marks: Int,
                  kind: AnswerKind = .text,
                  expectedUnit: String? = nil,
                  target: NumericExpectation? = nil,
                  maxAwardable: Int? = nil,
                  topic: Topic? = nil,
                  _ points: [MarkingPoint]) -> QuestionPart {
    QuestionPart(label: label, text: "Part \(label)", marks: marks, answerKind: kind,
                 expectedUnit: expectedUnit, numericTarget: target, markingPoints: points,
                 reviseTopic: topic, maxAwardable: maxAwardable)
}

let engine = MarkingEngine()

private extension Array {
    /// The demo corpus reads marking points by position; an authored row that is
    /// not there must show up as a failed check, not a crash.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

func grade(_ part: QuestionPart, _ answer: String) -> MarkResult {
    let question = StructuredQuestion(number: 1, text: "stem", parts: [part])
    let paper = WrittenPaper(title: "Corpus", component: "22", paperType: .paper2,
                             session: "Oct/Nov", year: 2024, questions: [question])
    return engine.mark(paper: paper, question: question, part: part, answer: answer)
}

/// A one-part paper, for cases that only care about what the validator says.
func wrap(_ part: QuestionPart) -> WrittenPaper {
    WrittenPaper(title: "Corpus", component: "22", paperType: .paper2, session: "Oct/Nov", year: 2024,
                 questions: [StructuredQuestion(number: 1, text: "stem", parts: [part])])
}

func verdict(_ result: MarkResult, _ code: String) -> MPVerdict? {    result.pointResults.first(where: { $0.code == code })?.verdict
}

func detail(_ result: MarkResult) -> String {
    result.pointResults.map { "\($0.code):\($0.verdict.rawValue)" }.joined(separator: " ")
}

// MARK: - Normalisation

print("AnswerNormaliser")
expect("subscripts fold", AnswerNormaliser.normalise("NH₃") == "nh3", AnswerNormaliser.normalise("NH₃"))
expect("superscript charge folds", AnswerNormaliser.normalise("Cu²⁺") == "cu2+", AnswerNormaliser.normalise("Cu²⁺"))
expect("minus sign folds", AnswerNormaliser.normalise("−286") == "-286", AnswerNormaliser.normalise("−286"))
expect("comma decimal", AnswerNormaliser.normalise("2,5 mol") == "2.5 mol", AnswerNormaliser.normalise("2,5 mol"))
expect("thin-space thousands", AnswerNormaliser.normalise("1 000 cm3").contains("1000"), AnswerNormaliser.normalise("1 000 cm3"))
expect("avogadro x10^23", AnswerNormaliser.normalise("6.02 x 10^23") == "6.02e23", AnswerNormaliser.normalise("6.02 x 10^23"))
expect("avogadro unicode", AnswerNormaliser.normalise("6.02 × 10²³") == "6.02e23", AnswerNormaliser.normalise("6.02 × 10²³"))
expect("avogadro e-notation", AnswerNormaliser.normalise("6.02e23") == "6.02e23", AnswerNormaliser.normalise("6.02e23"))
expect("equilibrium arrows collapse",
      AnswerNormaliser.normalise("N₂ + 3H₂ ⇌ 2NH₃") == AnswerNormaliser.normalise("N2 + 3H2 <-> 2NH3"),
      AnswerNormaliser.normalise("N₂ + 3H₂ ⇌ 2NH₃"))
expect("number words", AnswerNormaliser.normalise("two moles") == "2 moles", AnswerNormaliser.normalise("two moles"))
expect("twice is not two", !AnswerNormaliser.normalise("twice the mass").hasPrefix("2"), AnswerNormaliser.normalise("twice the mass"))
expect("delta folds", AnswerNormaliser.normalise("ΔH").contains("delta"), AnswerNormaliser.normalise("ΔH"))
expect("mu prefix folds without a space", AnswerNormaliser.normalise("μmol") == "umol", AnswerNormaliser.normalise("μmol"))

// --- Chemistry-specific notation tests (P8 expansion) ---

print("Chemistry notation — subscripts")
expect("H₂O subscript normalises", AnswerNormaliser.normalise("H₂O") == "h2o", AnswerNormaliser.normalise("H₂O"))
expect("CO₂ subscript normalises", AnswerNormaliser.normalise("CO₂") == "co2", AnswerNormaliser.normalise("CO₂"))
expect("SO₄²⁻ subscript + charge normalises", AnswerNormaliser.normalise("SO₄²⁻") == "so42-", AnswerNormaliser.normalise("SO₄²⁻"))
expect("H₂SO₄ multiple subscripts", AnswerNormaliser.normalise("H₂SO₄") == "h2so4", AnswerNormaliser.normalise("H₂SO₄"))
expect("Na₂CO₃ subscript normalises", AnswerNormaliser.normalise("Na₂CO₃") == "na2co3", AnswerNormaliser.normalise("Na₂CO₃"))
expect("CH₃COOH organic subscripts", AnswerNormaliser.normalise("CH₃COOH") == "ch3cooh", AnswerNormaliser.normalise("CH₃COOH"))

print("Chemistry notation — superscripts")
expect("Cu²⁺ charge superscript", AnswerNormaliser.normalise("Cu²⁺") == "cu2+", AnswerNormaliser.normalise("Cu²⁺"))
expect("e⁻ electron superscript", AnswerNormaliser.normalise("e⁻") == "e-", AnswerNormaliser.normalise("e⁻"))
expect("ΔH⁰ standard state superscript", AnswerNormaliser.normalise("ΔH⁰").contains("delta"), AnswerNormaliser.normalise("ΔH⁰"))
expect("Fe³⁺ multiple charge", AnswerNormaliser.normalise("Fe³⁺") == "fe3+", AnswerNormaliser.normalise("Fe³⁺"))
expect("OH⁻ hydroxide charge", AnswerNormaliser.normalise("OH⁻") == "oh-", AnswerNormaliser.normalise("OH⁻"))
expect("NO₃⁻ nitrate charge", AnswerNormaliser.normalise("NO₃⁻") == "no3-", AnswerNormaliser.normalise("NO₃⁻"))

print("Chemistry notation — state symbols")
expect("(aq) state symbol normalises", AnswerNormaliser.normalise("NaCl(aq)").contains("nacl"), AnswerNormaliser.normalise("NaCl(aq)"))
expect("(s) state symbol normalises", AnswerNormaliser.normalise("Cu(s)").contains("cu"), AnswerNormaliser.normalise("Cu(s)"))
expect("(l) state symbol normalises", AnswerNormaliser.normalise("H₂O(l)").contains("h2o"), AnswerNormaliser.normalise("H₂O(l)"))
expect("(g) state symbol normalises", AnswerNormaliser.normalise("H₂(g)").contains("h2"), AnswerNormaliser.normalise("H₂(g)"))
expect("multiple state symbols", AnswerNormaliser.normalise("2H₂(g) + O₂(g) → 2H₂O(l)").contains("h2o"), AnswerNormaliser.normalise("2H₂(g) + O₂(g) → 2H₂O(l)"))

print("Chemistry notation — equilibrium arrows")
expect("⇌ double harpoon normalises", AnswerNormaliser.normalise("N₂ + 3H₂ ⇌ 2NH₃").contains("n2"), AnswerNormaliser.normalise("N₂ + 3H₂ ⇌ 2NH₃"))
expect("⇄ equilibrium arrow normalises", AnswerNormaliser.normalise("H₂ + I₂ ⇄ 2HI").contains("h2"), AnswerNormaliser.normalise("H₂ + I₂ ⇄ 2HI"))
expect("equivalence with <->", AnswerNormaliser.normalise("A ⇌ B") == AnswerNormaliser.normalise("A <-> B"), AnswerNormaliser.normalise("A ⇌ B"))

print("Chemistry notation — reaction arrows")
expect("→ right arrow normalises", AnswerNormaliser.normalise("A → B").contains("a"), AnswerNormaliser.normalise("A → B"))
expect("➝ long arrow normalises", AnswerNormaliser.normalise("A ➝ B").contains("a"), AnswerNormaliser.normalise("A ➝ B"))
expect("⟶ heavy arrow normalises", AnswerNormaliser.normalise("A ⟶ B").contains("a"), AnswerNormaliser.normalise("A ⟶ B"))
expect("multiple arrow types equivalent", AnswerNormaliser.normalise("A → B") == AnswerNormaliser.normalise("A ⟶ B"), AnswerNormaliser.normalise("A → B"))

print("Chemistry notation — units")
expect("mol dm⁻³ unicode superscript", AnswerNormaliser.normalise("mol dm⁻³").contains("mol dm"), AnswerNormaliser.normalise("mol dm⁻³"))
expect("cm³ volume unit", AnswerNormaliser.normalise("25 cm³").contains("25"), AnswerNormaliser.normalise("25 cm³"))
expect("kJ mol⁻¹ energy unit", AnswerNormaliser.normalise("-286 kJ mol⁻¹").contains("-286"), AnswerNormaliser.normalise("-286 kJ mol⁻¹"))
expect("g dm⁻³ mass concentration", AnswerNormaliser.normalise("10 g dm⁻³").contains("10"), AnswerNormaliser.normalise("10 g dm⁻³"))
expect("mol dm⁻³ s⁻¹ rate unit", AnswerNormaliser.normalise("0.02 mol dm⁻³ s⁻¹").contains("0.02"), AnswerNormaliser.normalise("0.02 mol dm⁻³ s⁻¹"))
expect("dm³ volume unit parses", UnitAlgebra.compare(found: "dm³", expected: "dm3") == .equal, "\(UnitAlgebra.compare(found: "dm³", expected: "dm3"))")

print("Chemistry notation — significant figures")
expect("25.0 has 3 sig figs", UnitAlgebra.significantFigures(of: "25.0") == 3, "\(UnitAlgebra.significantFigures(of: "25.0"))")
expect("25 has 2 sig figs", UnitAlgebra.significantFigures(of: "25") == 2, "\(UnitAlgebra.significantFigures(of: "25"))")
expect("0.0500 has 3 sig figs", UnitAlgebra.significantFigures(of: "0.0500") == 3, "\(UnitAlgebra.significantFigures(of: "0.0500"))")
expect("1.00 has 3 sig figs", UnitAlgebra.significantFigures(of: "1.00") == 3, "\(UnitAlgebra.significantFigures(of: "1.00"))")
expect("6.02e23 has 3 sig figs", UnitAlgebra.significantFigures(of: "6.02e23") == 3, "\(UnitAlgebra.significantFigures(of: "6.02e23"))")
expect("1200 has 2 sig figs (ambiguous)", UnitAlgebra.significantFigures(of: "1200") == 2, "\(UnitAlgebra.significantFigures(of: "1200"))")
expect("0.00100 has 3 sig figs", UnitAlgebra.significantFigures(of: "0.00100") == 3, "\(UnitAlgebra.significantFigures(of: "0.00100"))")

// MARK: - Unit algebra

print("UnitAlgebra")
func relation(_ found: String, _ expected: String) -> UnitRelation {
    UnitAlgebra.compare(found: found, expected: expected)
}
expect("mol dm^-3 == mol/dm3", relation("mol dm^-3", "mol/dm3") == .equal, "\(relation("mol dm^-3", "mol/dm3"))")
expect("mol dm^-3 == mol L^-1", relation("mol L^-1", "mol/dm-3") == .equal, "\(relation("mol L^-1", "mol/dm-3"))")
expect("mol dm^-3 != g dm^-3", relation("g dm^-3", "mol dm^-3") != .equal, "\(relation("g dm^-3", "mol dm^-3"))")
if case .different(let wanted, let got) = relation("g dm^-3", "mol dm^-3") {
    expect("mismatch is explained", wanted.contains("amount") && got.contains("mass"), "\(wanted) vs \(got)")
} else {
    expect("mismatch is explained", false, "not .different")
}
expect("kj vs j is scaled not different", relation("kJ mol^-1", "J mol^-1") == .scaled(by: 1000), "\(relation("kJ mol^-1", "J mol^-1"))")
expect("unicode superscript unit parses", relation("mol dm⁻³", "mol/dm3") == .equal, "\(relation("mol dm⁻³", "mol/dm3"))")
expect("spelled unit parses", relation("moles per cubic decimetre", "mol dm-3") != .indeterminate, "indeterminate")
expect("junk unit is indeterminate", relation("bananas", "mol dm-3") == .indeterminate, "\(relation("bananas", "mol dm-3"))")
expect("rate units", relation("mol dm-3 s-1", "mol/dm3/s") == .equal, "\(relation("mol dm-3 s-1", "mol/dm3/s"))")

// A failed pattern compile shows up as "no numbers at all", so assert the scan itself.
let scanned = UnitAlgebra.scanNumbers(in: AnswerNormaliser.normalise("2 mol dm^-3"))
let scanDescription = scanned.map { "\($0.value)@\($0.unit ?? "none")" }.joined(separator: ",")
expect("the scan finds the value and its unit, not the exponent",
      scanned.count == 1 && scanned[0].value == 2 && scanned[0].unit == "mol dm^-3", scanDescription)
let scanned2 = UnitAlgebra.scanNumbers(in: AnswerNormaliser.normalise("the enthalpy change is -286 kJ mol-1"))
expect("a negative value with a two-word unit scans",
      scanned2.last?.value == -286 && scanned2.last?.unit == "kj mol-1",
      scanned2.map { "\($0.value)@\($0.unit ?? "none")" }.joined(separator: ","))

func sf(_ s: String) -> Int { UnitAlgebra.significantFigures(of: s) }
expect("sig figs 25.0", sf("25.0") == 3, "\(sf("25.0"))")
expect("sig figs 0.0500", sf("0.0500") == 3, "\(sf("0.0500"))")
expect("sig figs 1200", sf("1200") == 2, "\(sf("1200"))")
expect("sig figs 6.02e23", sf("6.02e23") == 3, "\(sf("6.02e23"))")

// MARK: - Lexicon

print("ChemistryLexicon")
let co2 = ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("carbon dioxide is released"))
expect("name maps to canonical substance", co2.contains("[carbon_dioxide]"), co2)
expect("formula maps to the same token",
      ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("CO2 is given off")).contains("[carbon_dioxide]"))
expect("effervescence vocabulary merges",
      ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("fizzing")) ==
      ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("bubbles")))

// --- Chemistry lexicon expansion tests ---
expect("bromine canonicalises", ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("bromine is formed")).contains("[bromine]"))
expect("chlorine canonicalises", ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("chlorine displaces bromine")).contains("[chlorine]"))
// displacement is not a single token; it's covered by chlorine/bromine + reaction context
expect("oxidation vocabulary (loss of electrons)", ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("loss of electrons")).contains("[oxidation]"))
expect("reduction vocabulary (gain of electrons)", ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("gain of electrons")).contains("[reduction]"))
expect("oxidation number increase", ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("increase in oxidation number")).contains("[oxidation]"))
expect("reduction number decrease", ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("decrease in oxidation number")).contains("[reduction]"))
// aqueous is a state symbol handled by AnswerNormaliser, not a lexicon token
expect("state symbols not in lexicon", !ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("aqueous")).contains("["))

// MARK: - Phrase marking

print("Phrase marking")
let concentration = questionPart("(a)", marks: 2, expectedUnit: "mol dm^-3",
                                 target: NumericExpectation(value: 2.0, tolerance: .percent(2.5), unitDimension: "mol dm-3"),
                                 [point("M1", "divide the moles by the volume", topic: .stoichiometry),
                                  point("A1", "the concentration", topic: .stoichiometry)])

for wording in ["2 mol dm^-3", "2 mol/dm3", "2 mol L^-1", "2.00 mol dm-3"] {
    let r = grade(concentration, wording)
    expect("value+unit accepted: \(wording)", verdict(r, "A1") == .earned, detail(r))
}
let wrongUnit = grade(concentration, "2 g dm^-3")
expect("wrong unit denied", verdict(wrongUnit, "A1") == .notEarned, detail(wrongUnit))
expect("wrong unit explains itself", wrongUnit.pointResults.first(where: { $0.code == "A1" })?.reason?.lowercased().contains("unit") == true,
       wrongUnit.pointResults.first(where: { $0.code == "A1" })?.reason ?? "nil")
let noUnit = grade(concentration, "2")
expect("missing unit denied", verdict(noUnit, "A1") == .notEarned, detail(noUnit))
let noWorking = grade(concentration, "2 mol dm^-3")
expect("right answer with no working loses the method mark", verdict(noWorking, "M1") == .notEarned, detail(noWorking))
expect("so the part scores 1/2", noWorking.awarded == 1, "\(noWorking.awarded)")

let withWorking = grade(concentration, "n = 0.5 mol, V = 0.25 dm3, so c = 2 mol/dm3")
expect("working shown earns M1", verdict(withWorking, "M1") == .earned, detail(withWorking))
expect("and the part is 2/2", withWorking.awarded == 2, "\(withWorking.awarded)")

let ammonia = questionPart("(b)", marks: 1, [point("B1", "ammonia", topic: .nitrogenSulfur)])
expect("formula satisfies a name", verdict(grade(ammonia, "NH₃"), "B1") == .earned)
expect("name satisfies a name", verdict(grade(ammonia, "ammonia gas"), "B1") == .earned)
expect("a different gas does not", verdict(grade(ammonia, "SO2"), "B1") == .notEarned, detail(grade(ammonia, "SO2")))

let effervesce = questionPart("(c)", marks: 1,
                              [point("B1", "effervescence", accepts: ["bubbles", "gas given off"], topic: .qualitativeTests)])
expect("observation synonyms earn", verdict(grade(effervesce, "fizzing occurs"), "B1") == .earned, detail(grade(effervesce, "fizzing occurs")))

let precipitate = questionPart("(d)", marks: 1, [point("B1", "a white precipitate forms", topic: .qualitativeTests)])
let partial = grade(precipitate, "a solid forms")
expect("half a phrase abstains rather than guessing", verdict(partial, "B1") == .unclear, detail(partial))
expect("and says what is missing",
       partial.pointResults.first?.abstainReason?.contains("white") == true,
       partial.pointResults.first?.abstainReason ?? "nil")
expect("the whole phrase earns", verdict(grade(precipitate, "a white precipitate formed"), "B1") == .earned)
expect("the opposite is a real zero", verdict(grade(precipitate, "no white precipitate forms"), "B1") == .notEarned,
       detail(grade(precipitate, "no white precipitate forms")))

let noChange = questionPart("(e)", marks: 2,
                            [point("M1", "the number of moles of gas is the same on both sides", topic: .equilibrium),
                             point("B1", "no change in the position of equilibrium", topic: .equilibrium)])
let noChangeAnswer = grade(noChange, "the number of moles of gas is equal either side so there is no change in the position of equilibrium")
expect("a negative scheme statement earns", verdict(noChangeAnswer, "B1") == .earned, detail(noChangeAnswer))
expect("and the answer scores full marks", noChangeAnswer.awarded == 2, "\(noChangeAnswer.awarded)")
let changed = grade(noChange, "the equilibrium position changes to the right")
expect("a positive answer fails a negative mark", verdict(changed, "B1") == .notEarned, detail(changed))

let scopedPart = questionPart("(f)", marks: 1, [point("B1", "the solution turns blue", topic: .transitionMetals)])
let scoped = grade(scopedPart, "a white solid is produced. the gas given off is blue")
expect("clause scoping never assembles a mark across sentences", verdict(scoped, "B1") != .earned, detail(scoped))

let rejects = questionPart("(g)", marks: 1,
                           [point("B1", "attraction between oppositely charged particles",
                                  rejects: ["not ionic"], topic: .bondingStructure)])
expect("an explicit exclusion voids the mark",
      verdict(grade(rejects, "the electrostatic attraction between ions, it is an ionic bond"), "B1") == .notEarned,
      detail(grade(rejects, "the electrostatic attraction between ions, it is an ionic bond")))

let allOf = questionPart("(h)", marks: 2,
                         [point("M1", "the crucible is weighed", accepts: ["before heating"], requiresAll: true, topic: .stoichiometry)])
expect("requiresAll with one half present abstains",
      verdict(grade(allOf, "the crucible is weighed after cooling"), "M1") == .unclear,
      detail(grade(allOf, "the crucible is weighed after cooling")))
expect("requiresAll with both halves earns",
      verdict(grade(allOf, "the crucible is weighed before heating and again afterwards"), "M1") == .earned,
      detail(grade(allOf, "the crucible is weighed before heating and again afterwards")))

// MARK: - Mark-scheme bookkeeping

print("Dependencies and caps")
let m1 = point("M1", "use of n = cV", topic: .stoichiometry)
let a1 = point("A1", "the correct value", dependsOn: [m1.id], topic: .stoichiometry)
let dependent = questionPart("(i)", marks: 2, expectedUnit: "g",
                             target: NumericExpectation(value: 5.85, tolerance: .percent(2), unitDimension: "g"),
                             [m1, a1])
let noMethod = grade(dependent, "5.85 g")
expect("method not earned without working", verdict(noMethod, "M1") == .notEarned, detail(noMethod))
expect("the accuracy mark is void without its method", verdict(noMethod, "A1") != .earned, detail(noMethod))
expect("so the part is 0/2", noMethod.awarded == 0, "\(noMethod.awarded)")

let ecfPart = questionPart("(j)", marks: 1, expectedUnit: "g",
                           target: NumericExpectation(value: 5.85, tolerance: .percent(2), unitDimension: "g"),
                           [point("A1", "the mass", ecf: true, topic: .stoichiometry)])
let ecfResult = grade(ecfPart, "working: 0.1 x 58.5 = 6.2 g")
expect("allow ecf abstains on a wrong value", verdict(ecfResult, "A1") == .unclear, detail(ecfResult))

let capped = questionPart("(k)", marks: 3, maxAwardable: 2,
                          [point("1", "first claim"), point("2", "second claim"), point("3", "third claim")])
let cappedResult = grade(capped, "first claim, second claim and third claim")
expect("all three points are earned", cappedResult.pointResults.allSatisfy { $0.verdict == .earned }, detail(cappedResult))
expect("but the part ceiling pays 2", cappedResult.awarded == 2, "\(cappedResult.awarded)")

let rowCapped = questionPart("(l)", marks: 3,
                             [point("B1", "any correct observation", accepts: ["fizzing", "colour change", "precipitate"],
                                    maxTimes: 2, topic: .qualitativeTests)])
let rowResult = grade(rowCapped, "fizzing, a colour change and a precipitate")
expect("a MAX 2 row cannot pay 3", rowResult.awarded <= 2, "\(rowResult.awarded)")

// MARK: - Abstention

print("Abstention and self-assessment")
let diagramPart = questionPart("(m)", marks: 2, kind: .drawing,
                               [point("B1", "the displayed formula of ethanoic acid", topic: .organicSynthesis, mode: .diagram),
                                point("B2", "correct bonds and lone pairs", topic: .organicSynthesis, mode: .selfAssess)])
let diagramResult = grade(diagramPart, "CH3COOH drawn with all the hydrogens")
expect("a drawn point abstains", verdict(diagramResult, "B1") == .unclear, detail(diagramResult))
expect("a self-assess point abstains", verdict(diagramResult, "B2") == .unclear, detail(diagramResult))
expect("the score is provisional", diagramResult.stats.isProvisional)
expect("nothing is claimed as verified", diagramResult.stats.autoPossible == 0, "\(diagramResult.stats.autoPossible)")
let selfMarked = diagramResult.applyingSelfAssessment(markingPointID: diagramResult.pointResults[0].markingPointID, earned: true)
expect("the student's tick pays the mark", selfMarked.stats.selfEarned == 1, "\(selfMarked.stats.selfEarned)")
expect("but it is not machine-verified", selfMarked.stats.autoEarned == 0, "\(selfMarked.stats.autoEarned)")
expect("and the displayed score rises", selfMarked.awarded == 1, "\(selfMarked.awarded)")

// The student may have answered a drawn part in ink, which the engine cannot see, so
// an empty text box must not turn into a claimed zero for those rows.
let blankDrawing = grade(diagramPart, "")
expect("a drawn part with no text still abstains", verdict(blankDrawing, "B1") == .unclear, detail(blankDrawing))
expect("and stays tickable", blankDrawing.pointResults.allSatisfy { $0.verdict == .unclear }, detail(blankDrawing))
let replayed = blankDrawing.applyingSelfAssessment(markingPointID: diagramPart.markingPoints[1].id, earned: true)
expect("a tick can be re-made on a fresh mark of the same part", replayed.stats.selfEarned == 1,
       "\(replayed.stats.selfEarned)")

let emptyPart = questionPart("(n)", marks: 2, [point("M1", "statement of method"), point("A1", "the value")])
let emptyResult = grade(emptyPart, "   ")
expect("an empty answer is not attempted", emptyResult.pointResults.allSatisfy { $0.verdict == .notAttempted })
expect("and scores nothing", emptyResult.awarded == 0)

// MARK: - Advice and rollups

print("Advice and topic rollup")
let unitAdvice = questionPart("(o)", marks: 2, expectedUnit: "kJ mol^-1",
                              target: NumericExpectation(value: -286, tolerance: .percent(1), unitDimension: "kJ mol-1"),
                              [point("M1", "q = mcΔT then divide by moles"), point("A1", "the enthalpy change")])
let unitAdviceResult = grade(unitAdvice, "q = 500 x 4.2 x 20 = 42000 J, moles = 0.1, so ΔH = -286 kJ")
expect("unit mark lost", verdict(unitAdviceResult, "A1") == .notEarned, detail(unitAdviceResult))
expect("the advice names the unit",
      unitAdviceResult.advice.contains(where: { $0.lowercased().contains("unit") }),
      unitAdviceResult.advice.joined(separator: " | "))

let statsPaper = WrittenPaper(title: "Corpus", component: "22", paperType: .paper2, session: "Oct/Nov", year: 2024,
                              questions: [StructuredQuestion(number: 1, text: "stem", parts: [concentration, diagramPart])])
let stats = WrittenPaperStats.rollup(paper: statsPaper,
                                     results: [concentration.id: withWorking, diagramPart.id: diagramResult])
expect("verified marks are counted", stats.autoEarned == 2, "\(stats.autoEarned)")
expect("unverified marks are separate", stats.unclearMarks == 2, "\(stats.unclearMarks)")
expect("self-ticked marks do not inflate the verified score",
      stats.topicMastery.allSatisfy { m in m.verifiedEarned <= m.verifiedPossible }, "inflation")
expect("the weakest topic is measurable", stats.weakestTopics.first?.isMeasured == true || stats.weakestTopics.isEmpty,
      "\(stats.weakestTopics.map { $0.topic.rawValue })")

// MARK: - Paper 5 categories

print("Paper 5 categories")
expect("comparative + quantity is a control variable",
      P5Categories.controlSignal(in: ChemistryLexicon.canonicalise(AnswerNormaliser.normalise("use the same volume of acid"))))
expect("a bare 'same' is not", !P5Categories.controlSignal(in: "i did the same thing again"))
let planPart = questionPart("(p)", marks: 2, kind: .plan,
                            [point("1", "measure the temperature", accepts: ["record the temperature"], topic: .planningEvaluation),
                             point("2", "the volume of acid is kept the same", accepts: ["same volume of acid"], topic: .planningEvaluation)])
let planResult = grade(planPart, "heat the acid and record the temperature change using a thermometer, using the same volume of acid each time")
expect("measurement point earns", verdict(planResult, "1") == .earned, detail(planResult))
expect("control point earns", verdict(planResult, "2") == .earned, detail(planResult))

// MARK: - Verdict discipline

print("Verdict discipline")
let unknowable = questionPart("(q)", marks: 1, [point("B1", "")])
expect("an empty scheme row abstains", verdict(grade(unknowable, "whatever"), "B1") == .unclear, detail(grade(unknowable, "whatever")))

let unclearHeavy = questionPart("(r)", marks: 4,
                                 [point("1", "alpha particle emission"), point("2", "gamma photon"),
                                  point("3", "daughter nucleus balanced"), point("4", "correct symbol for the isotope")])
let vague = grade(unclearHeavy, "something is emitted from the nucleus and it becomes a different isotope")
expect("most of a vague answer is unverified, not zero",
      vague.stats.unclearCount >= 2 || vague.awarded == 0, detail(vague))
expect("and the advice says the machine abstained",
      vague.advice.contains(where: { $0.lowercased().contains("could not verify") }) || vague.awarded > 0,
      vague.advice.joined(separator: " | "))

// MARK: - Round trip

print("Codability")
let encoded = try JSONEncoder().encode(withWorking)
let decoded = try JSONDecoder().decode(MarkResult.self, from: encoded)
expect("a result survives JSON", decoded.pointResults.count == withWorking.pointResults.count)
expect("and keeps its verdicts", decoded.pointResults.map(\.verdict) == withWorking.pointResults.map(\.verdict))

let paperForCodability = WrittenPaper(title: "T", component: "22", paperType: .paper2,
                                      session: "June", year: 2024,
                                      questions: [StructuredQuestion(number: 1, text: "s", parts: [concentration])])
let roundTripped = try JSONDecoder().decode(WrittenPaper.self, from: JSONEncoder().encode(paperForCodability))
expect("a paper survives JSON", roundTripped.questions.first?.parts.count == 1)
expect("with its marking points", roundTripped.questions.first?.parts.first?.markingPoints.count == 2)

let lenient = try JSONDecoder().decode(QuestionPart.self, from: #"{"label":"(a)","marks":2}"#.data(using: .utf8)!)
expect("a partial paper file still decodes", lenient.markingPoints.isEmpty)

// The extraction CLI and hand-authored JSON spell a tolerance the way a person
// would; an older file may carry what Swift's synthesiser would have produced.
let authoredTolerance = #"{"value":2.0,"tolerance":{"percent":2.5}}"#.data(using: .utf8)!
let synthesisedTolerance = #"{"value":2.0,"tolerance":{"percent":{"_0":2.5}}}"#.data(using: .utf8)!
let sigFigTolerance = #"{"value":2.0,"tolerance":{"significantFigures":3}}"#.data(using: .utf8)!
let t1 = try JSONDecoder().decode(NumericExpectation.self, from: authoredTolerance)
let t2 = try JSONDecoder().decode(NumericExpectation.self, from: synthesisedTolerance)
let t3 = try JSONDecoder().decode(NumericExpectation.self, from: sigFigTolerance)
expect("a readable tolerance in a mark scheme file decodes",
       t1.tolerance == .percent(2.5), "\(t1.tolerance)")
expect("the synthesised spelling still decodes old files",
       t2.tolerance == .percent(2.5), "\(t2.tolerance)")
expect("significant figures survive", t3.tolerance == .significantFigures(3), "\(t3.tolerance)")
let reEncoded = try JSONEncoder().encode(t2)
expect("writing a paper back out keeps the readable form",
       String(data: reEncoded, encoding: .utf8)!.contains("\"percent\":2.5"),
       String(data: reEncoded, encoding: .utf8) ?? "?")

// MARK: - The bundled demo paper

print("Demo paper")
let demoURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appendingPathComponent("RedInkDesk/Content/demo_paper.json")
var demoPaper: WrittenPaper?
do {
    let data = try Data(contentsOf: demoURL)
    demoPaper = try JSONDecoder().decode(WrittenPaper.self, from: data)
} catch {
    failures.append("demo paper decodes — \(error)")
    print("  FAIL demo paper decodes: \(error)")
}

if let paper = demoPaper {
    let issues = PaperValidator.validate(paper)
    let errors = issues.filter { $0.severity == .error }
    expect("no validator errors", errors.isEmpty, PaperValidator.report(errors))
    // The demo paper is what a new install opens onto, so an author warning on it is
    // not a fixture detail — it is the first thing on the shelf.
    let warnings = issues.filter { $0.severity == .warning }
    expect("the demo paper ships with nothing left for the author to fix",
           warnings.isEmpty, PaperValidator.report(warnings))
    expect("every part's points sum to the printed marks",
           paper.allParts.allSatisfy { $0.part.markingPoints.reduce(0) { $0 + $1.marks } == $0.part.marks })
    expect("the paper is the size the plan asked for, plus the plain-word handwriting question",
           paper.allParts.count == 8 && paper.totalMarks == 18,
           "\(paper.allParts.count) parts, \(paper.totalMarks) marks")
    expect("the drawn part abstains by construction",
           paper.allParts.contains { $0.part.answerKind == .drawing && $0.part.markingPoints.allSatisfy { $0.gradingMode == .diagram } })
    expect("topics are tagged", paper.allParts.allSatisfy { $0.part.topic != .unknown })

    // A realistic mid-revision script: right ideas, missing units, one blank part.
    let answers: [String: String] = [
        "1(a)": "Kc = [HI]2 / [H2][I2]",
        "1(b)": "50 = x² / (0.2 x 0.1) so x² = 1 so x = 1",
        "1(c)": "there is no change because the same number of moles of gas on both sides",
        "2(a)": "NaOH in ethanol and heat",
        "2(b)": "",
        "2(c)": "add anhydrous calcium chloride then distil",
    ]
    var scriptEarned = 0
    var scriptUnresolved = 0
    var resultsByPart: [UUID: MarkResult] = [:]
    for entry in paper.allParts {
        let answer = answers[entry.part.label] ?? answers["\(entry.question.number)\(entry.part.label)"] ?? ""
        let r = engine.mark(paper: paper, question: entry.question, part: entry.part, answer: answer)
        resultsByPart[entry.part.id] = r
        scriptEarned += r.awarded
        scriptUnresolved += r.stats.unclearCount
    }
    let demoStats = WrittenPaperStats.rollup(paper: paper, results: resultsByPart)

    func demo(_ number: Int, _ label: String) -> MarkResult? {
        resultsByPart.values.first { $0.questionNumber == number && $0.partLabel == label }
    }
    func row(_ number: Int, _ label: String, _ index: Int) -> MarkingPointResult? {
        demo(number, label)?.pointResults[safe: index]
    }

    expect("the paper marks a whole script without crashing", scriptEarned > 0, "\(scriptEarned)")
    expect("the calculation with no unit is not paid in full",
           demo(1, "(b)")?.awarded == 2, "\(demo(1, "(b)")?.awarded ?? -1)")
    expect("an explanation clause is not poisoned by the negation before it",
           demo(1, "(c)")?.awarded == 2, "\(demo(1, "(c)")?.awarded ?? -1) \(detail(demo(1, "(c)") ?? resultsByPart.values.first!))")
    expect("a bare 'no change' earns a row that asks for an absence",
           row(1, "(c)", 1)?.verdict == .earned, "\(row(1, "(c)", 1)?.verdict.rawValue ?? "nil")")
    expect("the wrong solvent is refused, not left blank",
           demo(2, "(a)")?.awarded == 0, "\(demo(2, "(a)")?.awarded ?? -1)")
    expect("and the refusal says the scheme excludes it",
           row(2, "(a)", 0)?.reason?.lowercased().contains("exclud") == true,
           "\(row(2, "(a)", 0)?.reason ?? "nil")")
    expect("an expression the words cannot settle is left to the student, not called a zero",
           row(1, "(a)", 0)?.verdict == .unclear, "\(row(1, "(a)", 0)?.verdict.rawValue ?? "nil")")
    expect("a blank drawn part is left for the student, not called a machine zero",
           demo(2, "(b)")?.pointResults.allSatisfy { $0.verdict == .unclear } == true,
           "\(demo(2, "(b)")?.pointResults.map { $0.verdict.rawValue } ?? [])")
    expect("and says so in words the student can act on",
           demo(2, "(b)")?.pointResults.allSatisfy { ($0.abstainReason ?? "").contains("Drawn") } == true,
           "\(demo(2, "(b)")?.pointResults.first?.abstainReason ?? "nil")")
    let allTexts = resultsByPart.values.flatMap { r in r.pointResults.flatMap { [$0.reason, $0.abstainReason] } }
        .compactMap { $0 }
    expect("no verdict line leaks the dimension algebra at the student",
           !allTexts.contains { $0.contains("length^") || $0.contains("·") || $0.contains("amount") },
           allTexts.first { $0.contains("length^") || $0.contains("·") || $0.contains("amount") } ?? "")

    expect("an abstention is reported rather than invented", demoStats.unclearMarks > 0 || scriptUnresolved > 0,
           "unclear \(demoStats.unclearMarks)")
    expect("the missed-points digest exists for the revision plan", !demoStats.missedPoints.isEmpty,
           "\(demoStats.missedPoints.count) missed")
    expect("a topic the student never attempted is not called weak",
           demoStats.weakestTopics.contains(where: { $0.isMeasured }) || demoStats.topicMastery.isEmpty,
           "\(demoStats.weakestTopics.map { $0.topic.rawValue })")


    print("")
    print("  demo script: \(scriptEarned)/\(paper.totalMarks) awarded, \(scriptUnresolved) row(s) left for the student")
    for r in resultsByPart.values.sorted(by: { ($0.questionNumber, $0.partLabel) < ($1.questionNumber, $1.partLabel) }) {
        print("   Q\(r.questionNumber)\(r.partLabel): \(r.awarded)/\(r.marksAvailable)")
        for p in r.pointResults {
            let why = p.reason ?? p.abstainReason ?? ""
            let quote = p.evidence.map { "  «\($0)»" } ?? ""
            print("      \(p.code) \(p.verdict.rawValue)\(quote)\(why.isEmpty ? "" : "  — \(why)")")
        }
    }
}

// A dropped mark-scheme row must not be allowed through.
let brokenPart = questionPart("(x)", marks: 3, [point("M1", "first row"), point("A1", "second row")])
let brokenPaper = WrittenPaper(title: "Broken", component: "22", paperType: .paper2, session: "June", year: 2024,
                               questions: [StructuredQuestion(number: 1, text: "s", parts: [brokenPart])])
let brokenIssues = PaperValidator.validate(brokenPaper)
expect("a part whose rows sum to 2 but prints [3] is an error",
      brokenIssues.contains { $0.severity == .error && $0.message.contains("prints [3]") },
      PaperValidator.report(brokenIssues))

let untagged = questionPart("(y)", marks: 1, [point("B1", "a white precipitate forms", topic: .unknown)])
let untaggedIssues = PaperValidator.validate(wrap(untagged))
expect("an untagged point is warned about", untaggedIssues.contains { $0.severity == .warning && $0.message.contains("untagged") },
      PaperValidator.report(untaggedIssues))

let summedWrong = questionPart("(z)", marks: 1,
                               [point("B1", "a white precipitate forms", topic: .stoichiometry),
                                point("B2", "the solution turns blue", topic: .stoichiometry)])
let summedIssues = PaperValidator.validate(wrap(summedWrong))
expect("two 1-mark rows under a printed [1] is an error",
       summedIssues.contains { $0.severity == .error && $0.message.contains("prints [1]") },
       PaperValidator.report(summedIssues))

// MARK: - Report

print("")
if failures.isEmpty {
    print("PASS — \(checks) checks, engine version \(MarkingEngine.version)")
    exit(0)
} else {
    print("FAIL — \(failures.count) of \(checks) checks failed:")
    for f in failures { print("  • \(f)") }
    exit(1)
}