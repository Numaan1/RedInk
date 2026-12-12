import Foundation
#if canImport(PDFKit)
import PDFKit
#endif
import RedInkCore
import RedInkImport

// PaperBuild — real Cambridge PDFs in, bundled WrittenPaper JSONs out.
// Usage: PaperBuild <qp.pdf> <ms.pdf> <out.json> | PaperBuild --dump <pdf>

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--scheme" {
    let url = URL(fileURLWithPath: args[1])
    let lines = try PDFWordReader.extractTextLines(from: url, name: url.lastPathComponent)
    let scheme = MarkSchemeTextParser.parse(lines)
    print("parts: \(scheme.parts.count)  sawTableHeader: \(scheme.sawTableHeader)  frontMatter: \(scheme.frontMatter.count)")
    for part in scheme.parts.prefix(80) {
        print("= \(part.ref) marks=\(part.marks.map(String.init) ?? "-") lead=\(part.lead?.prefix(40) ?? "-") points=\(part.points.count)")
        for p in part.points.prefix(5) { print("    [\(p.code)] \(p.gradingMode) \(p.statement.prefix(75))") }
    }
    exit(0)
}
if args.first == "--dump" {
    let url = URL(fileURLWithPath: args[1])
    let doc = try PDFWordReader.extract(from: url, name: url.lastPathComponent)
    for line in doc.content where line.page <= 4 {
        print(String(format: "p%d y=%5.1f x=%5.1f | %@", line.page, line.y, line.x,
                     String(line.text.prefix(95))))
    }
    exit(0)
}
guard args.count >= 3 else {
    print("usage: PaperBuild <qp.pdf> <ms.pdf> <out.json>")
    exit(2)
}
let qpURL = URL(fileURLWithPath: args[0])
let msURL = URL(fileURLWithPath: args[1])
let outURL = URL(fileURLWithPath: args[2])

guard let qpDoc = try? PDFWordReader.extract(from: qpURL, name: "question paper") else {
    print("FAIL could not read \(qpURL.lastPathComponent)")
    exit(1)
}
guard let msLines = try? PDFWordReader.extractTextLines(from: msURL, name: "mark scheme") else {
    print("FAIL could not read \(msURL.lastPathComponent)")
    exit(1)
}

let parsedPaper = QuestionPaperParser.parse(qpDoc)
let parsedScheme = MarkSchemeTextParser.parse(msLines)

let assembled = PaperAssembler.assemble(questionPaper: parsedPaper, scheme: parsedScheme,
                                        qpFileName: qpURL.lastPathComponent, msFileName: msURL.lastPathComponent)
var paper = assembled.paper
paper.isBundled = true
// Every cover page reads "Biology" and the shelf card already carries
// syllabus, component, session and year — the title names the paper itself.
paper.title = "Biology Paper 4"

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let data = try encoder.encode(paper)
try data.write(to: outURL, options: .atomic)

// Diagnostics
print("title: \(paper.title)")
print("syllabus/component/session/year: \(paper.syllabus)/\(paper.component)/\(paper.session)/\(paper.year)")
print("questions: \(paper.questions.count)  parts: \(paper.allParts.count)  totalMarks: \(paper.totalMarks)")
let withCrops = paper.allParts.filter { $0.part.crops.contains(where: \.isUsable) }.count
print("parts with usable crops: \(withCrops)/\(paper.allParts.count)")
print("unmatched scheme rows: \(assembled.unmatchedSchemeRows.count)")
for row in assembled.unmatchedSchemeRows.prefix(15) { print("  ! \(row.prefix(90))") }
print("parts without scheme: \(assembled.partsWithoutScheme.count)")
for ref in assembled.partsWithoutScheme { print("  ? \(ref)") }
print("parts without marking points: \(paper.allParts.filter { $0.part.markingPoints.isEmpty }.count)")
for (q, p) in paper.allParts where p.markingPoints.isEmpty {
    print("  empty: \(q.number)\(p.label) — \(p.text.prefix(70))")
}
