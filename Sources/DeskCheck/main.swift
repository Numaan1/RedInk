import Foundation
import RedInkCore
import RedInkDesk

// The desk corpus: papers in, marks out, and what survives closing the app. This is
// the half of Red Ink that has to be right before a Pencil ever touches it, and it
// runs here with no device, no SwiftUI and no simulator.
//
// Everything is written under REDINK_DESK_ROOT, which tools/host-check.sh points at a
// scratch directory. Without it the desk would be the real Documents folder, so the
// runner refuses to start.

guard ProcessInfo.processInfo.environment["REDINK_DESK_ROOT"] != nil else {
    FileHandle.standardError.write(Data("DeskCheck needs REDINK_DESK_ROOT — run it through tools/host-check.sh\n".utf8))
    exit(2)
}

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

/// A clean desk for every run, so a leftover file from last week cannot make this
/// one pass or fail.
let deskRoot = DeskPaths.root
let remover = FileManager.default
if remover.fileExists(atPath: deskRoot.path) {
    try? remover.removeItem(at: deskRoot)
}
DeskPaths.ensureFolders()
expect("the desk makes its folders", remover.fileExists(atPath: DeskPaths.papers.path))
expect("and honours the root it was pointed at", deskRoot.path == ProcessInfo.processInfo.environment["REDINK_DESK_ROOT"],
       deskRoot.path)

// MARK: - The shelf

let engine = MarkingEngine()
let shelf = PaperStore()
shelf.refresh()

expect("a fresh desk puts the bundled paper on the shelf", shelf.papers.count == 1,
       "\(shelf.papers.count) paper(s)")
expect("the shelf copy is a file the app owns, not a bundle reference",
       remover.fileExists(atPath: DeskPaths.file("demo_paper.json", in: DeskPaths.papers).path))
expect("the bundled paper reads as fair", shelf.papers.first?.isTrustworthy == true,
       shelf.papers.first.map { PaperValidator.report($0.issues) } ?? "none")
shelf.refresh()
expect("looking again does not duplicate the paper", shelf.papers.count == 1,
       "\(shelf.papers.count)")

guard let demo = shelf.papers.first else {
    print("\nFAIL — no paper to mark; the rest of the run is meaningless")
    exit(1)
}
let paper = demo.paper

/// Two parts can share a label across questions, so the finder takes a predicate and
/// the call sites name what they actually want.
func part(_ matches: (StructuredQuestion, QuestionPart) -> Bool) -> (StructuredQuestion, QuestionPart)? {
    for question in paper.questions {
        for candidate in question.parts where matches(question, candidate) {
            return (question, candidate)
        }
    }
    return nil
}

let calculation = part { _, p in p.label == "(b)" && p.answerKind != .drawing }
let drawnFixture = part { _, p in p.answerKind == .drawing }

// MARK: - A mark that comes back after the app is closed

let results = ResultStore()
var firstMark: MarkResult?
if let (question, target) = calculation {
    let answer = "50 = [HI]^2 / (0.20 x 0.10), [HI] = 1.0 mol dm-3"
    let marked = engine.mark(paper: paper, question: question, part: target, answer: answer)
    results.record(marked)
    firstMark = marked
    expect("marking a part stores it against the paper",
           results.result(for: target.id, in: paper.id)?.id == marked.id)

    let reopened = ResultStore()
    reopened.load(paperID: paper.id)
    expect("the mark is still there after the app is reopened",
           reopened.result(for: target.id, in: paper.id)?.awarded == marked.awarded,
           "\(reopened.result(for: target.id, in: paper.id)?.awarded ?? -1) vs \(marked.awarded)")
    expect("a reopening decodes the same verdicts, not a blank row per point",
           reopened.result(for: target.id, in: paper.id)?.pointResults.count == marked.pointResults.count)

    results.setDraft(answer, for: target.id, in: paper.id)
    expect("the half-written answer is kept with the marks",
           ResultStore().progress(paper.id).drafts[target.id] == nil,
           "a store that has not read the folder shows an empty draft")
    let again = ResultStore()
    again.load(paperID: paper.id)
    expect("and comes back the next time the paper is opened",
           again.draft(for: target.id, in: paper.id) == answer, again.draft(for: target.id, in: paper.id))
} else {
    expect("the demo paper has a calculation to mark", false, "no part (b)")
}

// MARK: - A sitting is a record, not a view

let saved = ResultStore()
expect("a paper with marks can be saved as a sitting", saved.sealAttempt(for: paper, thumbnail: nil))
expect("a second save makes a second sitting, not a rewrite",
       saved.sealAttempt(for: paper, thumbnail: nil)
           && saved.attempts(for: paper.id).count == 2,
       "\(saved.attempts(for: paper.id).count) sitting(s)")
expect("the sitting adds up the marks it was shown",
       saved.attempts(for: paper.id).last?.marks == firstMark?.awarded,
       "\(saved.attempts(for: paper.id).last?.marks ?? -1)")
expect("and remembers what the paper was worth",
       saved.attempts(for: paper.id).last?.available == paper.totalMarks)
expect("a sitting is a file of its own, not a section of the live progress",
       remover.fileExists(atPath: DeskPaths.sittings.path)
           && ((try? FileManager.default.contentsOfDirectory(atPath: DeskPaths.sittings.path)) ?? [])
               .filter { $0.hasSuffix(".json") }.count == 2,
       "Sittings folder holds the sealed records")

let emptyStore = ResultStore()
let emptyPaper = WrittenPaper(title: "Empty", component: "22", paperType: .paper2, session: "Oct/Nov",
                              year: 2024, questions: [])
expect("a paper with nothing marked cannot be saved as a sitting",
       !emptyStore.sealAttempt(for: emptyPaper, thumbnail: nil))

// Re-marking the part must not reach back into the sitting it came from — and must
// not delete it either, which is what happened when sittings shared a file with the
// live progress.
if let (question, target) = calculation {
    let worse = engine.mark(paper: paper, question: question, part: target, answer: "1.0")
    results.record(worse)

    let later = ResultStore()
    later.load(paperID: paper.id)
    let attempt = later.attempts(for: paper.id).first
    expect("re-marking a part does not rewrite a sitting already saved",
           attempt?.marks == firstMark?.awarded,
           "sitting says \(attempt?.marks ?? -1), the first mark was \(firstMark?.awarded ?? -1)")
    expect("and the sitting keeps every row it was given",
           attempt?.results.count == 1, "\(attempt?.results.count ?? -1) row(s)")
    expect("the live part now shows the newer mark",
           later.result(for: target.id, in: paper.id)?.awarded == worse.awarded)
    expect("both sittings survived the other store writing over the progress file",
           later.attempts(for: paper.id).count == 2,
           "\(later.attempts(for: paper.id).count) seen by a fresh store")
}

// MARK: - The mark the student gives themselves

if let (question, target) = part({ _, p in p.label == "(a)" }) {
    let undecided = engine.mark(paper: paper, question: question, part: target,
                                answer: "Kc = [HI]^2 / [H2][I2]")
    let firstUnclear = undecided.pointResults.first { $0.verdict == .unclear }
    expect("an expression the words cannot settle is left unclear",
           firstUnclear != nil, "\(undecided.pointResults.map { "\($0.code):\($0.verdict)" })")

    results.record(undecided)
    if let row = firstUnclear {
        // The same call the mark sheet's button makes.
        let ticked = undecided.applyingSelfAssessment(markingPointID: row.markingPointID, earned: true)
        results.record(ticked)

        let reopened = ResultStore()
        reopened.load(paperID: paper.id)
        let stored = reopened.result(for: target.id, in: paper.id)
        expect("a tick the student makes is stored, not just shown",
               stored?.pointResults.first { $0.id == row.id }?.verdict == .selfAssessed,
               "\(stored?.pointResults.map { "\($0.code):\($0.verdict)" } ?? [])")
        expect("and it is still counted as theirs, not the machine's",
               stored?.stats.autoEarned == undecided.stats.autoEarned,
               "verified \(stored?.stats.autoEarned ?? -1) vs \(undecided.stats.autoEarned)")
        expect("ticking registers in the student's own tally, so the sheet does not look stuck",
               (stored?.stats.selfEarned ?? -1) > 0,
               "self-awarded \(stored?.stats.selfEarned ?? -1)")
    }
} else {
    expect("the demo paper has an expression to leave undecided", false, "no part (a)")
}

// The Paper 4/5 case: the answer is a drawing, so the text box is empty and every
// row is the student's to decide. Their decision has to survive the app closing.
if let (question, drawn) = drawnFixture {
    let blankDrawn = engine.mark(paper: paper, question: question, part: drawn, answer: "")
    expect("a blank drawn part is left for the student rather than called a zero",
           blankDrawn.pointResults.allSatisfy { $0.verdict == .unclear },
           "\(blankDrawn.pointResults.map { "\($0.code):\($0.verdict)" })")

    results.record(blankDrawn)
    let theirOwn = blankDrawn.applyingSelfAssessment(markingPointID: blankDrawn.pointResults[0].markingPointID,
                                                    earned: true)
    results.record(theirOwn)

    let afterDrawing = ResultStore()
    afterDrawing.load(paperID: paper.id)
    let storedDrawn = afterDrawing.result(for: drawn.id, in: paper.id)
    expect("the tick on the drawing is still there after reopening",
           storedDrawn?.pointResults.first?.verdict == .selfAssessed,
           "\(storedDrawn?.pointResults.map { "\($0.code):\($0.verdict)" } ?? [])")
    expect("and the other row is still waiting for them",
           storedDrawn?.stats.unclearCount == 1, "\(storedDrawn?.stats.unclearCount ?? -1) left")
} else {
    expect("the demo paper has a part answered in ink", false, "no drawing part")
}

// MARK: - Papers the app will not pretend to understand

let brokenURL = DeskPaths.file("broken.json", in: DeskPaths.papers)
try? Data("{ this is not a paper".utf8).write(to: brokenURL)
let afterBroken = PaperStore()
afterBroken.refresh()
expect("an unreadable paper is reported, not swallowed", afterBroken.quarantined.count == 1,
       "\(afterBroken.quarantined.count)")
expect("and it is still on disk so the student can fix it",
       remover.fileExists(atPath: brokenURL.path))
expect("the readable paper is unaffected", afterBroken.papers.count == 1, "\(afterBroken.papers.count)")

// A paper whose rows do not add up to the marks it prints.
let unfair = WrittenPaper(
    title: "Unfair", component: "22", paperType: .paper2, session: "Oct/Nov", year: 2024,
    questions: [StructuredQuestion(number: 1, text: "stem", parts: [
        QuestionPart(label: "(a)", text: "State the colour.", marks: 1, answerKind: .text,
                     markingPoints: [
                         MarkingPoint(code: "M1", marks: 1, statement: "white", topic: .unknown),
                         MarkingPoint(code: "M2", marks: 1, statement: "precipitate", topic: .unknown),
                     ])
    ])]
)
let unfairURL = DeskPaths.file("unfair.json", in: DeskPaths.papers)
let encoded = try? JSONEncoder().encode(unfair)
if let encoded { try? encoded.write(to: unfairURL) }
let withUnfair = PaperStore()
withUnfair.refresh()
expect("a paper whose rows do not sum is listed but flagged",
       withUnfair.papers.count == 2 && withUnfair.papers.first { $0.paper.id == unfair.id }?.isTrustworthy == false,
       withUnfair.papers.map { "\($0.paper.title):\($0.isTrustworthy)" }.joined(separator: " "))
expect("and the flag says what is wrong in marks, not in codes",
       withUnfair.papers.first { $0.paper.id == unfair.id }?.errors.first?.message.contains("prints [1]") == true,
       withUnfair.papers.first { $0.paper.id == unfair.id }?.errors.map(\.message).joined(separator: " | ") ?? "")

// MARK: - Sittings outlive the shelf

let allSittings = ResultStore().allAttempts()
expect("every sitting on the desk is listed", allSittings.count >= 1, "\(allSittings.count)")
expect("newest first", zip(allSittings, allSittings.dropFirst()).allSatisfy { $0.date >= $1.date })
expect("a sitting names its own paper, so it reads without the shelf",
       allSittings.first?.paperTitle == paper.title, allSittings.first?.paperTitle ?? "nil")
expect("and carries the front page of it", allSittings.first?.paperLabel == "\(paper.syllabus)/\(paper.component)",
       allSittings.first?.paperLabel ?? "nil")

if let unfairLoaded = withUnfair.papers.first(where: { $0.paper.id == unfair.id }) {
    withUnfair.delete(unfairLoaded)
    expect("deleting a paper takes the file with it",
           !remover.fileExists(atPath: unfairURL.path))
    expect("and leaves the marks the student actually earned alone",
           ResultStore().allAttempts().count == allSittings.count,
           "\(ResultStore().allAttempts().count) sittings left")
}

// MARK: - Report

print("")
if failures.isEmpty {
    print("PASS — \(checks) desk checks against \(deskRoot.path)")
    exit(0)
} else {
    print("FAIL — \(failures.count) of \(checks) checks failed:")
    for f in failures { print("  • \(f)") }
    exit(1)
}
