import Foundation
import RedInkCore

/// One part of a mark scheme as the table gave it to us.
public struct ImportedSchemePart: Hashable, Sendable {
    /// The scheme's own reference, e.g. "4(b)(ii)".
    public var ref: String
    /// The marks column for this row, when the file printed one.
    public var marks: Int?
    /// A lead-in such as "any four from:" that governs the rows under it.
    public var lead: String?
    /// The points, in the order the scheme writes them.
    public var points: [MarkingPoint]
    /// Table text this parser could not turn into a point — shown to the
    /// student for confirmation rather than dropped.
    public var unclassified: [String]
    public var page: Int

    public init(ref: String, marks: Int? = nil, lead: String? = nil,
                points: [MarkingPoint] = [], unclassified: [String] = [], page: Int = 0) {
        self.ref = ref
        self.marks = marks
        self.lead = lead
        self.points = points
        self.unclassified = unclassified
        self.page = page
    }
}

public struct ImportedScheme: Sendable {
    public var parts: [ImportedSchemePart]
    /// Lines before the table began, i.e. the generic marking principles and the
    /// abbreviations key. Kept so the review screen can say what was skipped.
    public var frontMatter: [String]
    public var sawTableHeader: Bool

    public init(parts: [ImportedSchemePart] = [], frontMatter: [String] = [], sawTableHeader: Bool = false) {
        self.parts = parts
        self.frontMatter = frontMatter
        self.sawTableHeader = sawTableHeader
    }

    public func part(matching ref: String) -> ImportedSchemePart? {
        let needle = QuestionRef(normalised: ref)
        return parts.first { QuestionRef(normalised: $0.ref) == needle }
    }
}

/// Reads the mark scheme's three-column table out of an extracted document.
///
/// The scheme writes one marking point per row, terminated by a semicolon, with
/// alternatives separated by "/" and the span they apply to set off by commas.
/// All of that is only recoverable if the columns are found first, so the pass
/// learns where the question column is from the rows that carry a reference
/// like "5(b)(ii)" and treats anything further right as scheme content.
public enum MarkSchemeParser {

    /// "12", "3(a)", "3(a)(ii)", "3 (a) (iii)" — the whole of a question column.
    static let refPattern = "^\\d{1,2} ?(\\([0-9a-z]{1,3}\\)){0,3}$"
    private static let marksFractionOfWidth = 0.72

    public static func parse(_ document: ImportedDocument) -> ImportedScheme {
        var scheme = ImportedScheme()
        let lines = document.content
        guard let headerIndex = lines.firstIndex(where: isTableHeader) else {
            scheme.frontMatter = lines.map { $0.text }
            return scheme
        }
        scheme.sawTableHeader = true
        scheme.frontMatter = lines[..<headerIndex].map { $0.text }

        let table = Array(lines.dropFirst(headerIndex + 1))
        let refColumn = questionColumnX(in: table)
        var cursor = 0
        var current: (part: ImportedSchemePart, body: [String])?

        func close() {
            guard let pair = current else { return }
            var part = pair.part
            fill(into: &part, body: pair.body)
            scheme.parts.append(part)
            current = nil
        }

        while cursor < table.count {
            let line = table[cursor]
            cursor += 1
            if isTableHeader(line) { continue }
            if let ref = partRef(in: line, refColumn: refColumn) {
                close()
                var part = ImportedSchemePart(ref: ref, page: line.page)
                part.marks = marksValue(in: line, width: document.contentWidth)
                // Whatever the reference row says in the answer column belongs to
                // this part: sometimes it is only a lead-in ("any four from:"),
                // sometimes the first marking point itself.
                let opening = answerText(in: line, width: document.contentWidth)
                part.lead = opening.range(of: "from:", options: .caseInsensitive) != nil ? opening : nil
                var body: [String] = []
                if part.lead == nil, !opening.isEmpty { body.append(opening) }
                current = (part, body)
            } else if var pair = current {
                pair.body.append(line.text)
                current = pair
            } else {
                var part = ImportedSchemePart(ref: "(orphan)", page: line.page)
                part.unclassified = [line.text]
                scheme.parts.append(part)
            }
        }
        close()
        return scheme
    }

    // MARK: - Columns

    static func isTableHeader(_ line: ImportedLine) -> Bool {
        let heads = line.segments.map { $0.text.lowercased() }
        return heads.first == "question" && heads.contains("answer") && heads.contains("marks")
    }

    /// The x a question reference sits at. Parenthesised references are the
    /// tell: marking-point numbers are bare digits and always sit further in.
    private static func questionColumnX(in lines: [ImportedLine]) -> Double {
        var xs: [Double] = []
        for line in lines {
            guard let only = line.segments.first, isReference(only.text) else { continue }
            xs.append(only.x)
        }
        return ColumnMode.columnX(of: xs)
    }

    public static func isReference(_ text: String) -> Bool {
        text.range(of: refPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A line that opens a part: a reference in the question column, within a
    /// few points of it. Subscripted schemes sometimes start the same cell a
    /// little further out, so the tolerance is generous but never wide enough to
    /// reach the marking-point numbers.
    private static func partRef(in line: ImportedLine, refColumn: Double) -> String? {
        guard let first = line.segments.first else { return nil }
        guard isReference(first.text), first.x <= refColumn + 24 else { return nil }
        return QuestionRef(normalised: first.text).canonical
    }

    /// Everything the answer column holds on a line. The reference is the first
    /// segment and the marks are out at the right edge; anything between them is
    /// scheme wording.
    private static func answerText(in line: ImportedLine, width: Double) -> String {
        line.segments.dropFirst()
            .filter { $0.x < width * marksFractionOfWidth }
            .map { $0.text }
            .joined(separator: " ")
    }

    private static func marksValue(in line: ImportedLine, width: Double) -> Int? {
        for segment in line.segments.reversed() where segment.x > width * marksFractionOfWidth {
            let digits = segment.text.filter { $0.isNumber }
            if !digits.isEmpty, digits.count == segment.text.count, let value = Int(digits) {
                return value
            }
        }
        return nil
    }

    // MARK: - Rows

    /// Turn the body of one table row into marking points.
    private static func fill(into part: inout ImportedSchemePart, body: [String]) {
        let joined = body
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != part.lead }
            .joined(separator: " ")
        guard !joined.isEmpty else { return }

        // A block of "n marks if ..." lines is scored as a whole, which no
        // phrase-by-phrase engine can decide. The rule becomes the row the
        // student ticks, and the whole of the scheme's own text for the part —
        // the letter grid or the level table — travels with it so there is
        // something to check the tick against.
        let ruleLines = body.filter {
            $0.range(of: "\\d+ ?marks? if", options: [.regularExpression, .caseInsensitive]) != nil
        }
        if !ruleLines.isEmpty {
            part.points.append(MarkingPoint(code: "T1",
                                            marks: part.marks ?? ruleLines.count,
                                            statement: collapseSpaces(ruleLines.joined(separator: " ")),
                                            topic: .unknown,
                                            gradingMode: .selfAssess,
                                            notes: "This part is scored by the rule, not row by row.",
                                            msRowText: joined))
            return
        }

        var index = 0
        for clause in splitPoints(joined) {
            let cleaned = stripNumbering(clause)
            guard cleaned.count > 1 else { continue }

            // "AW the shape of the active site changes" is not a second mark —
            // it is the scheme admitting another wording of the row above.
            if cleaned.lowercased().hasPrefix("aw "), var last = part.points.last {
                let wording = String(cleaned.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                let variants = alternatives(in: collapseSpaces(wording.replacingOccurrences(of: ",", with: " ")))
                last.accepts.append(contentsOf: [variants.statement] + variants.accepts)
                last.msRowText = clause
                part.points.replaceSubrange((part.points.count - 1)..<part.points.count, with: [last])
                continue
            }

            if let point = markingPoint(for: cleaned, index: &index) {
                part.points.append(point)
            } else {
                part.unclassified.append(clause)
            }
        }
        if let wanted = countInLead(part.lead ?? "") {
            // "any four from:" is the scheme saying how many of these rows count.
            if part.marks == nil { part.marks = wanted }
        }
    }

    /// The scheme's own separators between marking points.
    private static func splitPoints(_ body: String) -> [String] {
        body.components(separatedBy: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func stripNumbering(_ clause: String) -> String {
        var text = clause
        if text.first?.isNumber == true {
            if let space = text.firstIndex(where: { !$0.isNumber }) {
                let digits = text[..<space].trimmingCharacters(in: .whitespaces)
                let rest = text[space...].trimmingCharacters(in: .whitespaces)
                // "1 mark for ..." is prose, not a numbered point.
                if digits.count <= 2, !rest.lowercased().hasPrefix("mark") { text = rest }
            }
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func markingPoint(for clause: String, index: inout Int) -> MarkingPoint? {
        let lowered = clause.lowercased()
        // Nothing but a marker ("AVP", "ecf") is not a claim in itself.
        if lowered.isEmpty { return nil }

        var statement = clause
        var accepts: [String] = []
        var rejects: [String] = []
        var ignores: [String] = []
        var ecf = false
        var maxAwardable: Int?
        var notes: [String] = []

        if lowered.contains("ecf") { ecf = true }
        if lowered.contains("avp") { notes.append("Alternative valid points are creditable.") }
        if lowered.contains("ora") { notes.append("Or reverse argument.") }
        if lowered.contains("owte") { notes.append("Or words to that effect.") }
        statement = withoutMarkers(statement, ["avp", "ora", "owte", "ecf", "AW"])
        if let range = statement.range(of: "max ", options: .caseInsensitive) {
            let tail = statement[range.upperBound...]
            let digits = tail.prefix { $0.isNumber }
            if let value = Int(digits) {
                maxAwardable = value
                let end = statement.index(range.upperBound, offsetBy: digits.count)
                statement = statement.replacingCharacters(in: range.lowerBound..<end, with: " ")
            }
        }

        // Pull the exclusions out before the alternatives, so "NOT ionic" never
        // becomes one of the ways to earn the mark.
        let extracted = extractRejects(from: statement)
        statement = extracted.clean
        rejects = extracted.rejects

        let variants = alternatives(in: statement)
        statement = variants.statement
        accepts = variants.accepts
        for chunk in statement.components(separatedBy: ",") {
            let piece = chunk.trimmingCharacters(in: .whitespaces)
            if piece.hasPrefix("I "), piece.count > 3, ignoresOrAccept(piece) {
                ignores.append(String(piece.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            }
        }
        statement = collapseSpaces(statement
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "  ", with: " "))

        guard statement.count >= 3 else { return nil }

        index += 1
        var point = MarkingPoint(code: "B\(index)",
                                 marks: 1,
                                 statement: statement,
                                 accepts: accepts,
                                 rejects: rejects,
                                 ignores: ignores,
                                 ecfAllowed: ecf,
                                 maxTimeAwardable: maxAwardable,
                                 topic: .unknown,
                                 gradingMode: .automatic,
                                 notes: notes.isEmpty ? nil : notes.joined(separator: " "),
                                 msRowText: clause)
        // A row with nothing left to match on — only a marker, or only an
        // exclusion — must not pretend to be auto-markable.
        if PhraseMatcher.requiredWords(phrase: statement, ignores: ignores).isEmpty {
            point.gradingMode = .selfAssess
        }
        return point
    }

    private static func ignoresOrAccept(_ piece: String) -> Bool {
        // "I" alone is the scheme's "ignore"; distinguish it from a word that
        // merely starts with the letter by requiring the space form already.
        !piece.dropFirst(2).isEmpty
    }

    /// "the, final / last / terminal, electron acceptor" becomes three whole
    /// sentences, the first of which is the statement and the rest accepts.
    static func alternatives(in text: String) -> (statement: String, accepts: [String]) {
        let chunks = text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        var choices: [[String]] = []
        for chunk in chunks {
            if chunk.contains(" / ") {
                choices.append(chunk.components(separatedBy: " / ")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty })
            } else {
                choices.append([chunk])
            }
        }

        var variants: [String] = []
        func walk(_ depth: Int, _ picked: [String]) {
            if depth == choices.count {
                let joined = collapseSpaces(picked.joined(separator: " "))
                if !joined.isEmpty, !variants.contains(joined) { variants.append(joined) }
                return
            }
            for option in choices[depth] {
                if variants.count > 8 { return }
                walk(depth + 1, picked + [option])
            }
        }
        walk(0, [])
        guard let first = variants.first else { return (text, []) }
        return (first, Array(variants.dropFirst()))
    }

    /// The scheme writes exclusions three ways — "(NOT ionic)", "covalent NOT
    /// ionic" and a ", NOT ammonia" clause. All three mean the same thing: the
    /// words after NOT must not be what earns the mark.
    private static func extractRejects(from text: String) -> (clean: String, rejects: [String]) {
        var out = text
        var found: [String] = []

        while let open = out.range(of: "(NOT ", options: .caseInsensitive) {
            guard let close = out.range(of: ")", range: open.upperBound..<out.endIndex) else { break }
            found.append(String(out[open.upperBound..<close.lowerBound])
                .trimmingCharacters(in: .whitespaces))
            out.removeSubrange(open.lowerBound..<close.upperBound)
        }

        if let inline = out.range(of: " NOT ", options: .caseInsensitive) {
            found.append(String(out[inline.upperBound...]).trimmingCharacters(in: .whitespaces))
            out = String(out[..<inline.lowerBound])
        }

        let kept = out.components(separatedBy: ",").filter { chunk in
            let piece = chunk.trimmingCharacters(in: .whitespaces)
            guard piece.uppercased().hasPrefix("NOT ") else { return true }
            found.append(String(piece.dropFirst(4)).trimmingCharacters(in: .whitespaces))
            return false
        }
        out = kept.joined(separator: ",")
        return (collapseSpaces(out), found.filter { !$0.isEmpty })
    }

    private static func withoutMarkers(_ text: String, _ markers: [String]) -> String {
        var out = text
        for marker in markers {
            out = out.replacingOccurrences(of: " \(marker)", with: "", options: .caseInsensitive)
            if out.lowercased().hasPrefix(marker.lowercased() + " ") {
                out = String(out.dropFirst(marker.count + 1))
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func collapseSpaces(_ text: String) -> String {
        var previousWasSpace = false
        var out = ""
        for ch in text {
            if ch == " " || ch == "\t" || ch == "\n" {
                if !previousWasSpace { out.append(" ") }
                previousWasSpace = true
            } else {
                out.append(ch)
                previousWasSpace = false
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// "any four from:" → 4.
    static func countInLead(_ lead: String) -> Int? {
        let words = lead.lowercased().split(separator: " ")
        guard let index = words.firstIndex(of: "any"), words.indices.contains(index + 2) else { return nil }
        let count = words[index + 1]
        let english: [String: Int] = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                                      "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
        if let value = english[String(count)] { return value }
        return Int(count)
    }
}
