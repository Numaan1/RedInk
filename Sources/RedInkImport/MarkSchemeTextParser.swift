import Foundation
import RedInkCore

/// Reads the mark scheme out of the PDF's own reading order.
///
/// The scheme's table defeats the geometric reader — its pages are rotated and
/// PDFKit's line selections come back as tall cell bands — but `page.string`
/// walks the table in the order a row-based grammar wants. Every 2022-onwards
/// UCLES scheme follows one shape, with the marks cell landing before or after
/// the answer cell without warning:
///
///     1(b) any four from:
///     1 oxygen is the, final / last / terminal, electron acceptor ;
///     ...
///     4
///
/// A reference opens a row, each `n … ;` (or `D1 …`-style coded) line is one
/// marking point, an unnumbered line continues the point above it, a lone
/// digit line carries the row's marks wherever the column happened to land,
/// and one-line rows end in "; 1" with everything inline.
public enum MarkSchemeTextParser {

    static let furniture: [NSRegularExpression] = [
        "dynamicpapers", "xtremepapers", "pastpapers", "bestexamhelp",
        "Cambridge International AS & A Level", "Mark Scheme", "PUBLISHED",
        "^May/June", "^Oct/Nov", "^March", "^(Feb|M|J|N)/",
        "^© Cambridge", "Cambridge University Press", "^Page \\d+ of \\d+$",
        "^9700/\\d{2}", "^\\d{4}/\\d{2}",
        "^\\* \\d{4,}\\d\\*$", "^This document consists of",
        "^Maximum Mark:", "^\\d+ hours$",
    ].compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    /// "1(b)", "2(a)(iii)" — a question reference opening a row. No space
    /// before the first bracket: "(so)" annotations ride a space behind a
    /// point number and must not read as a sub-reference. Bare two-digit
    /// refs ("10 any six from:") are handled separately in parse(_:).
    static let refPattern = "^\\d{1,2}\\([0-9a-z]{1,3}\\)(?:\\([0-9a-z]{1,3}\\)){0,1}"

    /// "1 oxygen is the …", "D1 rate of energy transfer …" — a coded point.
    static let pointPattern = "^(\\d{1,2}|[A-Z]{1,2}\\d{1,2})\\s+"

    /// "2 marks if three letters are correct" — a whole-row rule, not a point.
    static let rulePattern = "^\\d{1,2} marks? if\\b"

    public static func isFurniture(_ text: String) -> Bool {
        furniture.contains { regex in
            regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
    }

    public static func parse(_ lines: [(page: Int, text: String)]) -> ImportedScheme {
        var scheme = ImportedScheme()
        var current: (part: ImportedSchemePart, body: [String], points: [MarkingPoint])?
        var sawTableHeader = false
        var lastQuestionNumber = 0

        func close() {
            guard var pair = current else { return }
            current = nil
            pair.part.points = pair.points
            // Guidance lines that rode along with numbered points ("and any
            // one from:") stay with the row for the assembler's cap rules.
            if !pair.points.isEmpty, !pair.body.isEmpty {
                pair.part.unclassified = pair.body
            }
            // Rows with no numbered points are scored as one block: letter
            // tables by their rule, single-answer rows phrase by phrase.
            if pair.points.isEmpty {
                let joined = collapseSpaces(pair.body.joined(separator: " "))
                if !joined.isEmpty {
                    let byRule = joined.range(of: "\\d+ ?marks? if",
                                              options: .regularExpression) != nil
                    pair.part.points.append(MarkingPoint(
                        code: byRule ? "T1" : "A1", marks: pair.part.marks ?? 1,
                        statement: joined, topic: .unknown,
                        gradingMode: byRule ? .selfAssess : .automatic,
                        notes: byRule ? "This part is scored by the rule, not row by row." : nil,
                        msRowText: joined))
                }
            }
            scheme.parts.append(pair.part)
        }

        for (page, raw) in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            let lowered = line.lowercased()
            if lowered.hasPrefix("question") && lowered.contains("answer") {
                sawTableHeader = true
                close()
                continue
            }
            guard !isFurniture(line) else { continue }

            // A parenthesised reference always opens a row. A bare two-digit
            // one only does when it continues the question sequence and does
            // not continue the open row's point sequence — "10 1 internal ;"
            // after 9(b)(ii) is question 10, while "11 AVP ;" inside row 10
            // is point 11.
            var refRange: Range<String.Index>?
            if let m = line.range(of: refPattern, options: .regularExpression),
               m.lowerBound == line.startIndex {
                refRange = m
            } else if sawTableHeader, line.count > 3,
                      lowered.range(of: rulePattern, options: .regularExpression) == nil,
                      let b = line.range(of: "^\\d{1,2} ", options: .regularExpression),
                      b.lowerBound == line.startIndex,
                      let n = Int(line[b.lowerBound..<line.index(before: b.upperBound)]),
                      n == lastQuestionNumber + 1,
                      Int(current?.points.last?.code ?? "") != n - 1 {
                refRange = b.lowerBound..<line.index(before: b.upperBound)
            }

            if let ref = refRange {
                close()
                var part = ImportedSchemePart(ref: QuestionRef(normalised: String(line[ref])).canonical,
                                              page: page)
                let remainder = String(line[ref.upperBound...]).trimmingCharacters(in: .whitespaces)
                let opened = openRow(remainder, into: &part)
                current = (part, opened.body, opened.points)
                lastQuestionNumber = QuestionRef(normalised: String(line[ref])).question
                continue
            }

            guard current != nil else { continue }

            // A lone digit is the marks cell — it lands before or after the
            // answer, so record it and keep the row open.
            if let marks = Int(line), line.count <= 2 {
                current!.part.marks = marks
                continue
            }

            appendLine(line, to: &current!)
        }
        close()
        scheme.sawTableHeader = sawTableHeader
        return scheme
    }

    // MARK: - Row opening

    /// The text after the reference: a lead-in ("any four from:"), the first
    /// point of the row, or a whole one-line answer ending in its marks.
    static func openRow(_ remainder: String, into part: inout ImportedSchemePart)
        -> (body: [String], points: [MarkingPoint]) {
        guard !remainder.isEmpty else { return ([], []) }
        let lowered = remainder.lowercased()
        if lowered.range(of: rulePattern, options: .regularExpression) != nil {
            return ([remainder], [])
        }
        if lowered.range(of: pointPattern, options: .regularExpression) != nil {
            let m = remainder.range(of: pointPattern, options: .regularExpression)!
            let code = String(remainder[..<m.upperBound]).trimmingCharacters(in: .whitespaces)
            let statement = String(remainder[m.upperBound...]).trimmingCharacters(in: .whitespaces)
            return ([], [MarkingPoint(code: code, statement: clean(statement), topic: .unknown)])
        }
        // "3(c) DNA / promoter ; 1" — answer and marks share the line.
        if let m = remainder.range(of: ";\\s*\\d{1,2}\\s*$", options: .regularExpression) {
            let tail = remainder[m].trimmingCharacters(in: .whitespaces)
            part.marks = Int(tail.drop(while: { !$0.isNumber }))
            let answer = String(remainder[..<m.lowerBound]).trimmingCharacters(in: .whitespaces)
            return (answer.isEmpty ? [] : [answer], [])
        }
        part.lead = remainder
        return ([], [])
    }

    // MARK: - Row bodies

    /// One body line: either a new marking point or a continuation.
    static func appendLine(_ line: String, to pair: inout (part: ImportedSchemePart, body: [String], points: [MarkingPoint])) {
        let lowered = line.lowercased()
        // Whole-row rules and engine guidance are carried but not judged.
        if lowered.range(of: rulePattern, options: .regularExpression) != nil
            || lowered.hasPrefix("max ") || lowered.hasPrefix("ignore")
            || lowered.hasPrefix("do not accept") || lowered.hasPrefix("accept ")
            || lowered.hasPrefix("award ") || lowered.hasPrefix("award;")
            || lowered.hasPrefix("penalise") || lowered.hasPrefix("allow ")
            || lowered.hasPrefix("reject") {
            pair.body.append(line)
            return
        }
        if lowered.range(of: pointPattern, options: .regularExpression) != nil {
            addPoint(line, to: &pair)
            return
        }
        // Everything else continues the point above — wrapped rows, ";;;" runs,
        // letter-table cells.
        if !pair.points.isEmpty {
            pair.points[pair.points.count - 1].statement += " " + clean(line)
        } else {
            pair.body.append(line)
        }
    }

    static func addPoint(_ line: String, to pair: inout (part: ImportedSchemePart, body: [String], points: [MarkingPoint])) {
        let m = line.range(of: pointPattern, options: .regularExpression)!
        let code = String(line[..<m.upperBound]).trimmingCharacters(in: .whitespaces)
        let statement = String(line[m.upperBound...]).trimmingCharacters(in: .whitespaces)
        pair.points.append(MarkingPoint(code: code, statement: clean(statement), topic: .unknown))
    }

    static func clean(_ text: String) -> String {
        var t = text
        // A trailing ";" (or a run of them) is the row's own punctuation.
        while t.hasSuffix(";") { t.removeLast() }
        return collapseSpaces(t.trimmingCharacters(in: .whitespaces))
    }

    static func collapseSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
