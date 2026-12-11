import Foundation
import RedInkCore

/// Puts the two parsed files together into a paper the desk can mark.
///
/// The paper is the authority on what is asked and what a part is worth; the
/// scheme is the authority on what earns the marks. The assembler therefore
/// takes wording, marks and crops from the question paper, marking points from
/// the scheme, and reports the rows that did not find a home rather than
/// dropping them quietly.
public enum PaperAssembler {

    public struct Result: Sendable {
        public var paper: WrittenPaper
        /// Scheme rows whose reference matched no printed question.
        public var unmatchedSchemeRows: [String]
        /// Printed parts with no scheme row — usually a lead-in wording above a
        /// set of parts, but the review screen should say so either way.
        public var partsWithoutScheme: [String]

        public init(paper: WrittenPaper, unmatchedSchemeRows: [String] = [],
                    partsWithoutScheme: [String] = []) {
            self.paper = paper
            self.unmatchedSchemeRows = unmatchedSchemeRows
            self.partsWithoutScheme = partsWithoutScheme
        }
    }

    public static func assemble(questionPaper: ImportedQuestionPaper,
                                scheme: ImportedScheme,
                                qpFileName: String? = nil,
                                msFileName: String? = nil) -> Result {
        var consumed = [Bool](repeating: false, count: scheme.parts.count)
        var questions: [StructuredQuestion] = []
        var missingScheme: [String] = []

        // Rows are taken in reading order, each once. A mislabeled row in the
        // scheme itself (w22 prints 6(c)(ii) twice) then lands on the right
        // part instead of both piling onto the first match.
        func schemeRow(matching ref: String, printedMarks: Int?, allowFallback: Bool = true) -> ImportedSchemePart? {
            let canonical = QuestionRef(normalised: ref).canonical
            func take(_ index: Int) -> ImportedSchemePart {
                consumed[index] = true
                return scheme.parts[index]
            }
            for (index, row) in scheme.parts.enumerated() where !consumed[index] {
                guard row.ref != "(orphan)" else { continue }
                if QuestionRef(normalised: row.ref).canonical == canonical { return take(index) }
            }
            // Scheme typos happen: adopt an unconsumed sibling row of the
            // same worth when the part's own row never turned up.
            guard allowFallback, let cut = canonical.lastIndex(of: "(") else { return nil }
            let parent = String(canonical[..<cut])
            for (index, row) in scheme.parts.enumerated() where !consumed[index] {
                guard row.ref != "(orphan)", row.marks == printedMarks else { continue }
                let rowCanonical = QuestionRef(normalised: row.ref).canonical
                if rowCanonical != canonical && rowCanonical.hasPrefix(parent) { return take(index) }
            }
            return nil
        }

        for number in questionPaper.questions {
            let parts = questionPaper.parts
                .filter { QuestionRef(normalised: $0.ref).question == number }
            let canonicalRefs = parts.map { QuestionRef(normalised: $0.ref).canonical }
            var questionParts: [QuestionPart] = []
            for (index, printed) in parts.enumerated() {
                let ref = QuestionRef(normalised: printed.ref)
                // A parent with no scheme row of its own is the lead-in wording
                // above its sub-parts, not a markable part — no fallback, and
                // no part on the mark sheet.
                let hasChildren = canonicalRefs.contains {
                    $0 != canonicalRefs[index] && $0.hasPrefix(canonicalRefs[index])
                        && $0.dropFirst(canonicalRefs[index].count).hasPrefix("(")
                }
                let schemePart = schemeRow(matching: printed.ref, printedMarks: printed.marks,
                                           allowFallback: !hasChildren)
                if schemePart == nil { missingScheme.append(printed.ref) }
                if hasChildren && schemePart == nil { continue }

                var points = schemePart?.points ?? []

                // A part whose scheme rows do not add up to the printed marks
                // still imports — the validator flags it loudly on the shelf
                // rather than hiding the paper.
                let marks = printed.marks
                    ?? schemePart?.marks
                    ?? (points.isEmpty ? nil : points.reduce(0) { $0 + $1.marks })
                    ?? 0

                // A single point that speaks for the whole row (the parser's
                // own fallback) is worth exactly what the paper prints, even
                // when the scheme's marks cell was misread from formula debris.
                if points.count == 1, points[0].msRowText == points[0].statement,
                   marks > 0, points[0].marks != marks {
                    points[0].marks = marks
                }

                // "any two from:" is a cap the student plays under, not an
                // instruction to mark every row. UCLES spells the number out,
                // sometimes with words in between ("any three names plus
                // explanations from:") and sometimes mid-row ("plus two from:").
                // A cap governing only part of the row ("and any one from:")
                // still leaves the printed marks as the real limit.
                var cap: Int?
                let capText = ([schemePart?.lead] + (schemePart?.unclassified ?? []).map { Optional($0) })
                    .compactMap { $0 }.joined(separator: " ").lowercased()
                if let anyRange = capText.range(of: "any "),
                   capText[anyRange.upperBound...].contains("from") {
                    let words = ["one": 1, "single": 1, "pair": 2, "two": 2, "three": 3,
                                 "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8]
                    let token = capText[anyRange.upperBound...].prefix(while: { !$0.isWhitespace })
                    cap = words[String(token)] ?? Int(token.filter(\.isNumber))
                }
                if let parsed = cap {
                    cap = max(parsed, marks)
                } else if points.reduce(0) { $0 + $1.marks } > marks {
                    cap = marks
                }

                questionParts.append(QuestionPart(
                    label: ref.label,
                    text: printed.text,
                    marks: marks,
                    answerKind: printed.kind,
                    markingPoints: points,
                    crops: printed.crops,
                    maxAwardable: cap
                ))
            }

            questions.append(StructuredQuestion(
                number: number,
                text: questionPaper.stems[number] ?? "",
                parts: questionParts,
                crops: questionPaper.stemCrops[number] ?? []
            ))
        }

        let unmatched = scheme.parts.enumerated().compactMap { index, row in
            (!consumed[index] && row.ref != "(orphan)") ? row.ref : nil
        }

        let paper = WrittenPaper(
            title: questionPaper.title
                ?? "\(questionPaper.syllabus)/\(questionPaper.component) \(questionPaper.session) \(questionPaper.year)",
            syllabus: questionPaper.syllabus.isEmpty ? "9701" : questionPaper.syllabus,
            component: questionPaper.component,
            paperType: paperType(for: questionPaper.component),
            session: questionPaper.session,
            year: questionPaper.year,
            questions: questions,
            qpFileName: qpFileName,
            msFileName: msFileName
        )
        return Result(paper: paper,
                      unmatchedSchemeRows: unmatched,
                      partsWithoutScheme: missingScheme)
    }

    static func paperType(for component: String) -> PaperComponent {
        switch component.first {
        case "2": return .paper2
        case "4": return .paper4
        case "5": return .paper5
        default: return .paper4
        }
    }
}
