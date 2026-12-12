import Foundation
import RedInkCore
import RedInkImport

// Host-side grammar runner for the importer. Two fixtures, on purpose:
//
//  - a synthetic mark-scheme table, written out in this file, so the grammar is
//    tested on every machine and every commit;
//  - real Cambridge words, when the machine has them. Poppler gives the same
//    word-and-rect records PDFKit will hand the app, so the geometry rules are
//    tested against the thing they were written from. Point REDINK_IMPORT_MS and
//    REDINK_IMPORT_QP at .words.tsv files to include it.
//
// `swift run --scratch-path .build-host ImportCheck`

var failures = 0
func check(_ what: String, _ ok: Bool, _ detail: String = "") {
    print("  \(ok ? "ok  " : "FAIL") \(what)\(detail.isEmpty ? "" : " — \(detail)")")
    if !ok { failures += 1 }
}

// MARK: - Fixture plumbing

/// Lay words out on a fake A4-landscape table. Columns are where a Cambridge
/// mark scheme puts them: reference, answer, marks at the right edge. A row
/// with no reference is a continuation line — the scheme wraps a long answer
/// across several of those, and they must not open a new part.
func tableWords(rows: [(ref: String?, answer: String, marks: String?)], pageWidth: Double = 800) -> [ImportedWord] {
    var words: [ImportedWord] = []
    var y = 60.0
    func put(_ text: String, at x: Double, y: Double, page: Int = 1) {
        var cursor = x
        for piece in text.split(separator: " ") {
            let width = Double(piece.count) * 5.4
            words.append(ImportedWord(page: page, x: cursor, right: cursor + width, y: y, text: String(piece)))
            cursor += width + 3.0
        }
    }
    put("Question", at: 62, y: y)
    put("Answer", at: 128, y: y)
    put("Marks", at: pageWidth * 0.86, y: y)
    y += 24
    for row in rows {
        if let ref = row.ref { put(ref, at: 70, y: y) }
        put(row.answer, at: 128, y: y)
        if let marks = row.marks { put(marks, at: pageWidth * 0.86, y: y) }
        y += 24
    }
    return words
}

// MARK: - The grammar, on a fixture this file owns

let syntheticRows: [(ref: String?, answer: String, marks: String?)] = [
    ("2(a)", "any two from:", "2"),
    (nil, "1 the temperature rises so the particles move faster ;", nil),
    (nil, "2 there are more successful collisions per second ;", nil),
    ("3", "oxygen is the, final / last / terminal, electron acceptor ;", "1"),
    (nil, "glucose is split into two pyruvate, NOT amino acid ;", nil),
    ("2(b)(i)", "the enzyme denatures ; AW the shape of the active site changes ;", nil),
    ("4", "the graph is a straight line through the origin ;", "1"),
    (nil, "3 marks if all four letters are correct", nil),
]
let syntheticWords = tableWords(rows: syntheticRows)
let synthetic = ImportedDocument(words: syntheticWords)
let scheme = MarkSchemeParser.parse(synthetic)
check("the table header is found", scheme.sawTableHeader)
check("four parts are read", scheme.parts.count == 4, "\(scheme.parts.map { $0.ref })")
let partA = scheme.parts.first { $0.ref == "2(a)" }
check("the marks column is read as the part's marks", partA?.marks == 2, "\(partA?.marks ?? -1)")
check("a lead-in is kept", partA?.lead?.contains("from:") == true, "\(partA?.lead ?? "nil")")
check("a lead-in is not mistaken for a marking point", partA?.points.count == 2,
      "\(partA?.points.map { $0.statement } ?? [])")
let q3 = scheme.parts.first { $0.ref == "3" }
check("the wording on the reference row is not thrown away",
      q3?.points.first?.statement.contains("oxygen") == true,
      "\(q3?.points.map { $0.statement } ?? [])")
check("marking points split on the scheme's semicolons", (q3?.points.count ?? 0) == 2,
      "\(q3?.points.map { $0.statement } ?? [])")
let first = q3?.points.first
check("alternatives become whole sentences, not slash soup",
      first?.accepts.contains("oxygen is the last electron acceptor") == true,
      "statement=\(first?.statement ?? "nil") accepts=\(first?.accepts ?? [])")
check("a NOT entry is a rejection, never a way to earn the mark",
      q3?.points.contains { $0.rejects.contains("amino acid") } == true,
      "\(q3?.points.map { $0.rejects } ?? [])")
let partB = scheme.parts.first { $0.ref == "2(b)(i)" }
check("AW joins the row above instead of inventing a mark",
      partB?.points.count == 1 && partB?.points.first?.accepts.contains("the shape of the active site changes") == true,
      "\(partB?.points.map { $0.statement + " | " + $0.accepts.joined(separator: " | ") } ?? [])")
let q4 = scheme.parts.first { $0.ref == "4" }
check("an aggregate scoring rule is offered to the student, not auto-marked",
      q4?.points.count == 1 && q4?.points.first?.gradingMode == .selfAssess,
      "\(q4?.points.map { "\($0.code):\($0.gradingMode.rawValue)" } ?? [])")
check("numbered marking points do not lose their own code",
      partA?.points.map { $0.code } == ["B1", "B2"], "\(partA?.points.map { $0.code } ?? [])")
check("no statement keeps the scheme's own punctuation",
      scheme.parts.flatMap { $0.points }.allSatisfy { !$0.statement.contains(";") && !$0.statement.contains("/") },
      "\(scheme.parts.flatMap { $0.points }.map { $0.statement })")

// The reference shape has to be strict: a marking point numbered "4" must not
// open a new part, or every scheme with numbered rows collapses into junk.
check("numbered marking points are not read as question references",
      QuestionRef(normalised: "4").canonical == "4" && scheme.parts.count == 4)
check("a reference canonicalises across spaces and levels",
      QuestionRef(normalised: "3 (b) (ii)").canonical == QuestionRef(normalised: "3(b)(ii)").canonical)
check("a whole question covers its own parts",
      QuestionRef(normalised: "3(b)").covers(QuestionRef(normalised: "3(b)(ii)"))
          && !QuestionRef(normalised: "3(b)").covers(QuestionRef(normalised: "3(a)(i)")))

// MARK: - The question paper's grammar, on a fixture this file owns

/// One printed row of a question paper.
struct PaperRow {
    var number: String?
    var label: String?
    var body: String
    var marks: String?
    /// Where the wording starts when there is no label beside it.
    var bodyX: Double?
}

/// Lay a fake Cambridge question paper out on a portrait A4 sheet, the way the
/// real one is set: question numbers in a left column at 49.6, lettered parts
/// hanging under them at 72.3, roman sub-labels out at the x of the body text
/// they introduce, the `[N]` marks at the right edge, and the page number alone
/// in the top margin.
///
/// The gaps are the point. A word 10pt from the end of the number is set as one
/// run of words with it, so "3 Humans detect sucrose" arrives as a single line
/// whose first word is not a number — and a column detector that only looks at
/// segments loses that question, and every question after it.
func paperWords(pages: [[PaperRow]]) -> [ImportedWord] {
    var words: [ImportedWord] = []
    func put(_ text: String, at x: Double, y: Double, page: Int) {
        var cursor = x
        for piece in text.split(separator: " ") {
            let width = Double(piece.count) * 5.4
            words.append(ImportedWord(page: page, x: cursor, right: cursor + width, y: y, text: String(piece)))
            cursor += width + 3.0
        }
    }
    for (index, rows) in pages.enumerated() {
        let page = index + 1
        // The printed page number: a bare digit, centred, in the top band.
        put("\(page)", at: 291, y: 36, page: page)
        var y = 70.0
        for row in rows {
            if let number = row.number { put(number, at: 49.6, y: y, page: page) }
            var cursor = row.bodyX ?? 95.0
            if let label = row.label {
                // Roman sub-labels sit out at the body's x; letters hang in the
                // part column. That is what makes them indistinguishable from
                // wording by position alone.
                let labelX: Double = QuestionPaperParser.isRoman(String(label.dropFirst().dropLast())) ? 95.0 : 72.3
                put(label, at: labelX, y: y, page: page)
                cursor = labelX + Double(label.count) * 5.4 + 8
            }
            put(row.body, at: cursor, y: y, page: page)
            if let marks = row.marks { put(marks, at: 533, y: y, page: page) }
            y += 13
        }
    }
    return words
}

let paperPages: [[PaperRow]] = [
    // The cover: a barcode of unrelated digits, and the paper's identity.
    [PaperRow(body: "95615097519", bodyX: 17.7),
     PaperRow(body: "BIOLOGY 9700/41 May/June 2024", bodyX: 49.6),
     PaperRow(body: "Paper 4 Structured Questions", bodyX: 49.6)],
    // Question 1: a stem, a part whose wording wraps, a part with its marks.
    [PaperRow(number: "1", body: "Oxygen is needed for aerobic respiration in cells."),
     PaperRow(label: "(a)", body: "Fig. 1.1 shows a mitochondrion."),
     PaperRow(body: "Name the areas labelled A and B."),
     PaperRow(label: "(b)", body: "Explain why ATP synthesis stops.", marks: "[4]"),
     PaperRow(body: "A ......... B .........")],
    // Question 2: the letter printed on the number's own row, then two romans
    // that belong under it rather than beside each other.
    [PaperRow(number: "2", label: "(a)", body: "Coordination involves two systems."),
     PaperRow(label: "(i)", body: "Identify one similarity.", marks: "[2]"),
     PaperRow(label: "(ii)", body: "Explain why acetylcholine is paracrine.", marks: "[2]")],
    // Question 3: no parts at all, and its number set so close to its wording
    // that the two print as one run.
    [PaperRow(number: "3", body: "Humans detect sucrose using chemoreceptor cells.", bodyX: 65),
     PaperRow(body: ".........", marks: "[6]", bodyX: 72.3)],
]
let syntheticPaperWords = paperWords(pages: paperPages)
let syntheticPaper = ImportedDocument(words: syntheticPaperWords)
let read = QuestionPaperParser.parse(syntheticPaper)
check("the paper's identity is read off the cover",
      read.syllabus == "9700" && read.component == "41" && read.year == 2024,
      "\(read.syllabus)/\(read.component) \(read.session) \(read.year) — \(read.title ?? "none")")
check("the parts are the ones the paper printed",
      read.parts.map { $0.ref } == ["1(a)", "1(b)", "2(a)", "2(a)(i)", "2(a)(ii)", "3"],
      "\(read.parts.map { $0.ref })")
check("page numbers and a barcode are not questions", read.questions == [1, 2, 3], "\(read.questions)")
check("a part keeps the wording printed under it",
      read.part(matching: "1(a)")?.text.contains("Name the areas labelled A and B") == true,
      read.part(matching: "1(a)")?.text ?? "nil")
check("a roman nests under the letter it follows",
      read.part(matching: "2(a)(i)") != nil && read.part(matching: "2(a)(ii)") != nil)
check("the marks on the part's own row belong to that part",
      read.part(matching: "1(b)")?.marks == 4 && read.part(matching: "2(a)(ii)")?.marks == 2,
      "\(read.part(matching: "1(b)")?.marks ?? -1)/\(read.part(matching: "2(a)(ii)")?.marks ?? -1)")
check("a question printed without parts is answered as a whole",
      read.part(matching: "3")?.marks == 6, "\(read.part(matching: "3")?.marks.map(String.init) ?? "nil")")
check("the printed writing lines are not read as the question",
      read.parts.allSatisfy { $0.text.range(of: #"\.{3,}"#, options: .regularExpression) == nil },
      "\(read.parts.filter { $0.text.range(of: #"\.{3,}"#, options: .regularExpression) != nil }.map { $0.ref })")
check("no part swallows the margin number of the page it continues on",
      read.part(matching: "1(b)")?.text == "Explain why ATP synthesis stops. A B",
      read.part(matching: "1(b)")?.text ?? "nil")
check("the lead-in above a set of parts is kept as its own wording",
      read.part(matching: "2(a)")?.text.contains("Coordination involves two systems") == true,
      read.part(matching: "2(a)")?.text ?? "nil")
check("every part knows where it is printed",
      read.parts.allSatisfy { !$0.crops.isEmpty && $0.crops.allSatisfy { $0.isUsable } },
      "\(read.parts.filter { $0.crops.isEmpty }.map { $0.ref })")
check("a part whose wording wraps onto the next row has room for both",
      (read.part(matching: "1(a)")?.crops.first?.height ?? 0) >= 20,
      "\(read.part(matching: "1(a)")?.crops.first?.rect ?? [])")
check("a question with no parts is cropped from its own wording",
      read.part(matching: "3")?.crops.first?.pageNumber == 4,
      "\(read.part(matching: "3")?.crops.map { "\($0.pageNumber):\($0.rect)" } ?? [])")

// MARK: - The assembler: the two parses become one paper

let assembled = PaperAssembler.assemble(questionPaper: read, scheme: scheme)
let written = assembled.paper
check("the cover's identity carries into the written paper",
      written.syllabus == "9700" && written.component == "41" && written.year == 2024 && written.paperType == .paper4,
      "\(written.syllabus)/\(written.component) \(written.paperType.rawValue) \(written.year)")
check("the questions are the paper's own", written.questions.map { $0.number } == [1, 2, 3],
      "\(written.questions.map { $0.number })")
check("every printed part arrives", written.allParts.count == 6, "\(written.allParts.count)")
check("a roman nests under its letter in the assembled paper",
      written.allParts.contains { $0.question.number == 2 && $0.part.label == "(a)(ii)" })
check("marks come from the paper even where the scheme is silent",
      written.allParts.first { $0.question.number == 1 && $0.part.label == "(b)" }?.part.marks == 4,
      "\(written.allParts.first { $0.question.number == 1 && $0.part.label == "(b)" }?.part.marks ?? -1)")
check("scheme rows with no question are reported, not dropped",
      assembled.unmatchedSchemeRows == ["2(b)(i)", "4"], "\(assembled.unmatchedSchemeRows)")
check("parts the scheme never answers are named",
      assembled.partsWithoutScheme.count == 4, "\(assembled.partsWithoutScheme)")
check("a part with no scheme rows still knows what it asks",
      written.allParts.first { $0.part.label == "(a)(i)" }?.part.text.contains("similarity") == true,
      written.allParts.first { $0.part.label == "(a)(i)" }?.part.text ?? "nil")

// MARK: - The phone's reader, against real PDF bytes
//
// On the phone there is no pdftotext; PDFWordReader reads the PDF itself. So
// the two fixtures are drawn back into actual PDF files at the same
// coordinates, and the whole pipeline — reader, parsers, assembler — runs on
// what comes off the bytes.

#if canImport(PDFKit) && canImport(CoreText) && !os(macOS)
import PDFKit
import CoreText

/// Draw words top-left, as the fixtures measure them, onto real PDF pages.
func fixturePDF(words: [ImportedWord], pageWidth: Double, pageHeight: Double, to url: URL) {
    var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
    guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { return }
    let font = CTFontCreateWithName("Helvetica" as CFString, 9, nil)
    let ascent = CTFontGetAscent(font)
    for page in 1...(words.map { $0.page }.max() ?? 1) {
        ctx.beginPDFPage(nil)
        for word in words where word.page == page {
            guard let attributed = CFAttributedStringCreate(nil, word.text as CFString,
                                                            [kCTFontAttributeName: font] as CFDictionary) else { continue }
            let line = CTLineCreateWithAttributedString(attributed)
            ctx.saveGState()
            ctx.textPosition = CGPoint(x: word.x, y: pageHeight - word.y - ascent)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }
        ctx.endPDFPage()
    }
    ctx.closePDF()
}

let fixtureDir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("redink-fixture-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: fixtureDir, withIntermediateDirectories: true)
let schemePDF = fixtureDir.appendingPathComponent("fixture_scheme.pdf")
let questionPDF = fixtureDir.appendingPathComponent("fixture_paper.pdf")
fixturePDF(words: syntheticWords, pageWidth: 800, pageHeight: 842, to: schemePDF)
fixturePDF(words: syntheticPaperWords, pageWidth: 595, pageHeight: 842, to: questionPDF)

if let schemeDoc = try? PDFWordReader.extract(from: schemePDF, name: "fixture_scheme") {
    check("the reader reopens its own mark scheme PDF", schemeDoc.pageCount == 1, "\(schemeDoc.pageCount)")
    if ProcessInfo.processInfo.environment["REDINK_ROUND_DEBUG"] != nil {
        print("    — reader words: \(schemeDoc.lines.reduce(0) { $0 + $1.segments.count }) segments in \(schemeDoc.lines.count) lines")
        for line in schemeDoc.lines {
            print("    L\(line.page)@\(Int(line.y)) \(line.segments.map { "x\(Int($0.x))[\($0.text.prefix(40))]" }.joined(separator: " "))")
        }
    }
    let roundScheme = MarkSchemeParser.parse(schemeDoc)
    let roundNamed = roundScheme.parts.filter { $0.ref != "(orphan)" }
    check("the PDF-drawn scheme parses into the same parts", roundNamed.map { $0.ref } == ["2(a)", "3", "2(b)(i)", "4"],
          "\(roundNamed.map { $0.ref })")
    let roundThree = roundNamed.first { $0.ref == "3" }
    check("the PDF-drawn alternatives still split", roundThree?.points.count == 2,
          "\(roundThree?.points.map { $0.statement } ?? [])")
    check("the PDF-drawn NOT entry is still a rejection",
          roundThree?.points.contains { $0.rejects.contains("amino acid") } == true)
} else {
    check("the reader opens its own mark scheme PDF", false)
}

if let paperDoc = try? PDFWordReader.extract(from: questionPDF, name: "fixture_paper") {
    check("the reader reopens its own question paper PDF", paperDoc.pageCount == 4, "\(paperDoc.pageCount)")
    let roundPaper = QuestionPaperParser.parse(paperDoc)
    check("the PDF-drawn cover still identifies the paper",
          roundPaper.syllabus == "9700" && roundPaper.component == "41" && roundPaper.year == 2024,
          "\(roundPaper.syllabus)/\(roundPaper.component) \(roundPaper.year)")
    check("the PDF-drawn parts are the printed ones",
          roundPaper.parts.map { $0.ref } == ["1(a)", "1(b)", "2(a)", "2(a)(i)", "2(a)(ii)", "3"],
          "\(roundPaper.parts.map { $0.ref })")
    check("the PDF-drawn marks still land on their parts",
          roundPaper.part(matching: "1(b)")?.marks == 4 && roundPaper.part(matching: "3")?.marks == 6)
} else {
    check("the reader opens its own question paper PDF", false)
}

var roundAssembled: Bool?
if let schemeDoc = try? PDFWordReader.extract(from: schemePDF),
   let paperDoc = try? PDFWordReader.extract(from: questionPDF) {
    let result = PaperAssembler.assemble(questionPaper: QuestionPaperParser.parse(paperDoc),
                                         scheme: MarkSchemeParser.parse(schemeDoc))
    roundAssembled = result.paper.totalMarks == 18 && result.unmatchedSchemeRows == ["2(b)(i)", "4"]
}
check("the whole phone pipeline, on real PDF bytes, builds the same paper",
      roundAssembled == true, "\(String(describing: roundAssembled))")
#endif

// MARK: - Real Cambridge files, when this machine has them

func loadWords(_ path: String) -> [ImportedWord]? {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    var out: [ImportedWord] = []
    for line in text.split(separator: "\n") {
        let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard cols.count == 6,
              let page = Int(cols[0]), let x = Double(cols[1]),
              let right = Double(cols[2]), let y = Double(cols[3]),
              let bottom = Double(cols[4]) else { continue }
        out.append(ImportedWord(page: page, x: x, right: right, y: y, bottom: bottom, text: cols[5]))
    }
    return out.isEmpty ? nil : out
}

var realScheme: ImportedScheme?
var realPaper: ImportedQuestionPaper?

if let msPath = ProcessInfo.processInfo.environment["REDINK_IMPORT_MS"],
   let words = loadWords(msPath) {
    print("\nreal mark scheme: \(msPath)")
    let document = ImportedDocument(words: words)
    let real = MarkSchemeParser.parse(document)
    realScheme = real
    let named = real.parts.filter { $0.ref != "(orphan)" }
    check("the real scheme has parts", named.count >= 10, "\(named.count) parts, \(document.lines.count) lines")
    check("every part is named like a question",
          named.allSatisfy { MarkSchemeParser.isReference($0.ref) },
          "\(named.filter { !MarkSchemeParser.isReference($0.ref) }.map { $0.ref })")
    let withPoints = named.filter { !$0.points.isEmpty }
    check("most parts got marking points", withPoints.count * 2 >= named.count,
          "\(withPoints.count)/\(named.count)")
    let pointTotal = named.reduce(0) { $0 + $1.points.count }
    check("points are worth marks", named.reduce(0) { $0 + $1.points.reduce(0) { $0 + $1.marks } } >= pointTotal)
    for part in named.prefix(6) {
        print("    \(part.ref) [\(part.marks.map(String.init) ?? "?")] \(part.lead ?? "")")
        for point in part.points.prefix(3) {
            print("        \(point.code) \(point.gradingMode.rawValue): \(point.statement)"
                  + (point.accepts.isEmpty ? "" : "  | alt: \(point.accepts[0])"))
        }
        if !part.unclassified.isEmpty { print("        ? \(part.unclassified.count) row(s) unclassified") }
    }
} else {
    print("\n(no real mark scheme on this machine — set REDINK_IMPORT_MS to a .words.tsv to grade against one)")
}

if let qpPath = ProcessInfo.processInfo.environment["REDINK_IMPORT_QP"],
   let words = loadWords(qpPath) {
    print("\nreal question paper: \(qpPath)")
    let paperDocument = ImportedDocument(words: words)
    let paper = QuestionPaperParser.parse(paperDocument)
    realPaper = paper
    check("the paper's own identity is read off the cover",
          paper.syllabus == "9700" && paper.component == "41" && paper.year == 2024,
          "\(paper.syllabus)/\(paper.component) \(paper.session) \(paper.year) — \(paper.title ?? "no subject")")
    check("parts are found", paper.parts.count >= 15, "\(paper.parts.count) parts")
    check("every part knows what it asks",
          paper.parts.allSatisfy { $0.text.count > 3 },
          "\(paper.parts.filter { $0.text.count <= 3 }.map { $0.ref })")
    check("the marks printed on the part are found on most parts",
          paper.parts.filter { $0.marks != nil }.count * 4 >= paper.parts.count * 3,
          "\(paper.parts.filter { $0.marks != nil }.count)/\(paper.parts.count)")
    check("no part kept its [N] bracket in the question text",
          paper.parts.allSatisfy { !$0.text.contains("[") },
          "\(paper.parts.filter { $0.text.contains("[") }.map { $0.ref })")
    let refs = paper.parts.map { $0.ref }
    check("each part is named once", Set(refs).count == refs.count,
          "\(refs.filter { refs.firstIndex(of: $0) != refs.lastIndex(of: $0) })")
    check("every part knows the region of the paper it was printed in",
          paper.parts.allSatisfy { !$0.crops.isEmpty && $0.crops.allSatisfy { $0.isUsable } },
          "\(paper.parts.filter { $0.crops.isEmpty || !$0.crops.allSatisfy { $0.isUsable } }.map { $0.ref })")
    check("the crops stay on real pages",
          paper.parts.flatMap { $0.crops }.allSatisfy { $0.pageNumber <= paperDocument.pageCount },
          "pages \(paperDocument.pageCount)")
    for part in paper.parts.prefix(3) {
        for crop in part.crops {
            print("    crop \(part.ref) p\(crop.pageNumber) \(crop.rect.map { String(format: "%.1f", $0) })")
        }
    }
    for part in paper.parts.prefix(6) {
        print("    \(part.ref) [\(part.marks.map(String.init) ?? "?")] \(part.kind.rawValue): "
              + part.text.prefix(90) + (part.text.count > 90 ? "…" : ""))
    }
    if ProcessInfo.processInfo.environment["REDINK_IMPORT_LINES"] != nil {
        for line in paperDocument.content where line.page >= (paperDocument.content.last?.page ?? 0) - 1 {
            print("    L\(line.page)@\(Int(line.y)) x=\(Int(line.x)) \(line.text.prefix(80))")
        }
    }
    if ProcessInfo.processInfo.environment["REDINK_IMPORT_DEBUG"] != nil {
        print("    — every part —")
        for part in paper.parts {
            print("    \(part.ref) [\(part.marks.map(String.init) ?? "?")] \(part.kind.rawValue): "
                  + part.text.prefix(70) + (part.text.count > 70 ? "…" : ""))
        }
        for question in paper.questions {
            print("    stem \(question): \((paper.stems[question] ?? "").prefix(90))")
        }
    }
} else {
    print("(no real question paper on this machine — set REDINK_IMPORT_QP to a .words.tsv)")
}

// The two files are imported as a pair, and the pair has one hard rule: a mark
// the student cannot be asked is a mark the app cannot give. A paper part with no
// scheme row is fine — that is the lead-in wording above a set of parts.
if let scheme = realScheme, let paper = realPaper {
    print("\nreal pair: every scheme row against the paper's parts")
    let rows = scheme.parts.filter { $0.ref != "(orphan)" }
    let unasked = rows.filter { paper.part(matching: $0.ref) == nil }
    check("every mark-scheme row has a question behind it", unasked.isEmpty,
          "\(unasked.map { $0.ref })")
    let schemeMarks = rows.reduce(0) { $0 + ($1.marks ?? $1.points.reduce(0) { $0 + $1.marks }) }
    let paperMarks = paper.parts.compactMap { $0.marks }.reduce(0, +)
    check("the two files agree on what the paper is worth", schemeMarks == paperMarks,
          "paper \(paperMarks)  |  scheme \(schemeMarks)")
    if ProcessInfo.processInfo.environment["REDINK_IMPORT_DEBUG"] != nil {
        print("    scheme rows: \(rows.map { $0.ref })")
        print("    paper parts: \(paper.parts.map { $0.ref })")
        print("    unmarked parts: \(paper.parts.filter { $0.marks == nil }.map { $0.ref })")
    }
}

print(failures == 0 ? "\nPASS — importer grammar" : "\nFAIL — \(failures) importer check(s)")
exit(failures == 0 ? 0 : 1)
