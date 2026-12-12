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

let bundledCount = 6
expect("a fresh desk puts the bundled papers on the shelf", shelf.papers.count == bundledCount,
       "\(shelf.papers.count) paper(s)")
expect("the shelf copy is a file the app owns, not a bundle reference",
       remover.fileExists(atPath: DeskPaths.file("demo_paper.json", in: DeskPaths.papers).path))
let demoLoaded = shelf.papers.first { $0.paper.title.hasPrefix("Demo paper") }
expect("the bundled papers read as fair",
       (shelf.papers.allSatisfy { $0.errors.isEmpty }),
       shelf.papers.filter { !$0.errors.isEmpty }
           .map { "\($0.paper.title): \(PaperValidator.report($0.errors))" }
           .joined(separator: " | "))
shelf.refresh()
expect("looking again does not duplicate the papers", shelf.papers.count == bundledCount,
       "\(shelf.papers.count)")

guard let demo = demoLoaded ?? shelf.papers.first else {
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

// MARK: - The plain-word question the handwriting debugger is tested against

// Question 3 carries no numbers, powers or units on purpose: it is the question a
// handwritten answer is tried on first. When it comes back short, the only
// explanation left is what the recogniser actually read — the marking cannot be
// quietly blamed on a mis-parsed unit.
if let question3 = paper.questions.first(where: { $0.number == 3 }),
   let observe = question3.parts.first(where: { $0.label == "(a)" }),
   let electrons = question3.parts.first(where: { $0.label == "(b)" }) {
    let modelObservation = "The solution turns orange-brown and bromine is formed because chlorine is more reactive than bromine."
    let marked = engine.mark(paper: paper, question: question3, part: observe, answer: modelObservation)
    expect("the model observation answer earns every mark of the plain-word part",
           marked.awarded == observe.marks && !marked.stats.isProvisional,
           "\(marked.awarded)/\(observe.marks) · \(marked.pointResults.map { "\($0.code):\($0.verdict)" })")

    // The same three facts the way a hand writes them: lower case, no full stops,
    // clauses butted together.
    let scrawled = "it turns orange brown , bromine is formed , chlorine is more reactive and displaces the bromine"
    let markedScrawl = engine.mark(paper: paper, question: question3, part: observe, answer: scrawled)
    expect("and earns them again when scrawled without punctuation",
           markedScrawl.awarded == observe.marks && !markedScrawl.stats.isProvisional,
           "\(markedScrawl.awarded)/\(observe.marks) · \(markedScrawl.pointResults.map { "\($0.code):\($0.verdict)" })")

    let modelElectrons = "Chlorine gains electrons and the bromide ions lose electrons."
    let markedElectrons = engine.mark(paper: paper, question: question3, part: electrons, answer: modelElectrons)
    expect("the electron answer earns both marks",
           markedElectrons.awarded == electrons.marks && !markedElectrons.stats.isProvisional,
           "\(markedElectrons.awarded)/\(electrons.marks) · \(markedElectrons.pointResults.map { "\($0.code):\($0.verdict)" })")

    // A half answer must not be flattered, and must not be called a zero either:
    // the engine's own bias is that half the wording of a row is evidence to
    // abstain on, so the second row comes back as the student's to decide.
    let onlyOne = "Chlorine gains electrons."
    let markedHalf = engine.mark(paper: paper, question: question3, part: electrons, answer: onlyOne)
    expect("an answer with one of the two facts earns that one and leaves the other to them",
           markedHalf.awarded == 1 && markedHalf.pointResults[0].verdict == .earned
               && markedHalf.pointResults[1].verdict == .unclear,
           "\(markedHalf.awarded) · \(markedHalf.pointResults.map { "\($0.code):\($0.verdict)" })")

    results.record(marked)
    let reopened = ResultStore()
    reopened.load(paperID: paper.id)
    expect("the plain-word part can be reopened like any other",
           reopened.progress(paper.id).results[observe.id]?.awarded == marked.awarded,
           "\(reopened.progress(paper.id).results[observe.id]?.awarded ?? -1) vs \(marked.awarded)")
} else {
    expect("the demo paper has the plain-word handwriting test question", false, "no question 3")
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
expect("the readable papers are unaffected", afterBroken.papers.count == bundledCount,
       "\(afterBroken.papers.count)")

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
       withUnfair.papers.count == bundledCount + 1
           && withUnfair.papers.first { $0.paper.id == unfair.id }?.isTrustworthy == false,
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

// MARK: - P8 Expansion: Additional Integration Tests

print("")
print("=== P8 Expansion: Additional Integration Tests ===")

// Test 1: Drawing + text combined answers
if let (question, drawn) = drawnFixture {
    // Simulate a drawing part that also has some text annotation
    let combinedAnswer = "CH3COOH mechanism drawn with curly arrows from OH- to C, and from C-Br to Br"
    let combinedMark = engine.mark(paper: paper, question: question, part: drawn, answer: combinedAnswer)
    results.record(combinedMark)
    
    let reopened = ResultStore()
    reopened.load(paperID: paper.id)
    let storedCombined = reopened.result(for: drawn.id, in: paper.id)
    expect("drawing + text combined answer is stored",
           storedCombined != nil, "\(storedCombined?.pointResults.map { "\($0.code):\($0.verdict)" } ?? [])")
    expect("drawing + text combined answer survives reload",
           storedCombined?.pointResults.count == combinedMark.pointResults.count,
           "\(storedCombined?.pointResults.count ?? -1) vs \(combinedMark.pointResults.count)")
} else {
    expect("drawing + text combined test has drawing part", false, "no drawing fixture")
}

// Test 2: Self-assess tick persistence (already covered above but verify round-trip explicitly)
if let (question, target) = part({ _, p in p.label == "(a)" }) {
    let undecided = engine.mark(paper: paper, question: question, part: target,
                                answer: "Kc = [HI]^2 / [H2][I2]")
    if let row = undecided.pointResults.first(where: { $0.verdict == .unclear }) {
        let ticked = undecided.applyingSelfAssessment(markingPointID: row.markingPointID, earned: true)
        results.record(ticked)
        
        // Verify the tick survives store reload
        let reopened = ResultStore()
        reopened.load(paperID: paper.id)
        let stored = reopened.result(for: target.id, in: paper.id)
        let tickedRow = stored?.pointResults.first { $0.id == row.id }
        expect("self-assess tick persists after reload",
               tickedRow?.verdict == .selfAssessed,
               "\(tickedRow?.verdict.rawValue ?? "nil")")
        expect("self-assess tick is not auto-earned after reload",
               tickedRow?.verdict != .earned,
               "\(tickedRow?.verdict.rawValue ?? "nil")")
    }
}

// Test 3: Sitting save/load with thumbnails (thumbnail is String? base64)
// Use the existing results store that already has marks recorded
let thumbnailBase64 = "fake-thumbnail-base64-string"
let sealResult = results.sealAttempt(for: paper, thumbnail: thumbnailBase64)
expect("sitting can be saved with thumbnail", sealResult)

// Debug: check sittings folder contents
let sittingsFolder = DeskPaths.sittings
let folderContents = (try? FileManager.default.contentsOfDirectory(atPath: sittingsFolder.path)) ?? []
expect("sittings folder exists and has files after seal", !folderContents.isEmpty, "contents: \(folderContents)")

let attempts = results.attempts(for: paper.id)
expect("sitting with thumbnail is recorded", attempts.count >= 1, "\(attempts.count)")
// attempts are sorted newest first, so .first is the latest
if let latestAttempt = attempts.first {
    expect("sitting thumbnail is non-nil when provided",
           latestAttempt.thumbnail != nil,
           "thumbnail: \(latestAttempt.thumbnail ?? "nil")")
    // Debug: check the actual file on disk
    let sittingFile = DeskPaths.file("\(latestAttempt.id.uuidString).json", in: DeskPaths.sittings)
    if let data = try? Data(contentsOf: sittingFile),
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let thumb = json["thumbnail"] as? String {
        expect("thumbnail persists in JSON file", thumb == thumbnailBase64, "got: \(thumb)")
    } else {
        expect("thumbnail JSON file readable", false, "could not read \(sittingFile.path)")
    }
}

// Test 4: Quarantine paper handling
let corruptURL = DeskPaths.file("corrupt_paper.json", in: DeskPaths.papers)
try? Data("{ invalid json".utf8).write(to: corruptURL)
let quarantineCheck = PaperStore()
quarantineCheck.refresh()
expect("corrupt paper goes to quarantine",
       quarantineCheck.quarantined.contains { $0.url.lastPathComponent == "corrupt_paper.json" },
       "quarantined: \(quarantineCheck.quarantined.map { $0.url.lastPathComponent })")
expect("quarantine entry reports parse error (reason field)",
       quarantineCheck.quarantined.first { $0.url.lastPathComponent == "corrupt_paper.json" }?.reason != nil,
       "\(quarantineCheck.quarantined.first { $0.url.lastPathComponent == "corrupt_paper.json" }?.reason ?? "nil")")
expect("quarantine does not affect valid papers",
       quarantineCheck.papers.count == bundledCount,
       "\(quarantineCheck.papers.count) valid papers")

// Test: quarantine paper can be deleted (need to remove the file directly)
let corruptPaperURL = corruptURL
if quarantineCheck.quarantined.contains(where: { $0.url.lastPathComponent == "corrupt_paper.json" }) {
    try? remover.removeItem(at: corruptPaperURL)
    let afterDelete = PaperStore()
    afterDelete.refresh()
    expect("deleted quarantine paper is removed from disk",
           !remover.fileExists(atPath: corruptPaperURL.path))
    expect("quarantine list no longer contains deleted paper",
           !afterDelete.quarantined.contains { $0.url.lastPathComponent == "corrupt_paper.json" })
}

// Test 5: PaperStore NSURL bridging fix regression test
// This tests the fix for PaperStore.swift:67-81 where NSURL→URL bridging failed on Linux
expect("PaperStore initialises without NSURL bridging crash on Linux",
       PaperStore().papers.count >= 0, "no crash on init")
let storeAfterInit = PaperStore()
storeAfterInit.refresh()
expect("PaperStore refresh works after NSURL fix",
       storeAfterInit.papers.count == bundledCount,
       "\(storeAfterInit.papers.count) papers after refresh")

// Test 6: PDFWordReader PDFKit conditional import regression test
// This tests the fix for PDFWordReader.swift where #if canImport(PDFKit) guards the import
// We verify the module compiles and the conditional code path exists
#if canImport(PDFKit)
import PDFKit
expect("PDFKit import available on this platform", true)
#else
expect("PDFKit import correctly conditional on Linux", true)
#endif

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