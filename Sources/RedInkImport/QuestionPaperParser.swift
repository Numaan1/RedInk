import Foundation
import RedInkCore

/// One part as the question paper printed it.
public struct ImportedQuestionPart: Hashable, Sendable {
    public var ref: String
    /// The question text and every line of the part's own wording, with the
    /// printed answer lines removed.
    public var text: String
    public var marks: Int?
    public var page: Int
    public var kind: AnswerKind
    /// Where the part is printed, so the app can show the question itself.
    public var crops: [QuestionCrop]

    public init(ref: String, text: String, marks: Int? = nil, page: Int = 0, kind: AnswerKind = .text,
                crops: [QuestionCrop] = []) {
        self.ref = ref
        self.text = text
        self.marks = marks
        self.page = page
        self.kind = kind
        self.crops = crops
    }
}

public struct ImportedQuestionPaper: Sendable {
    public var questions: [Int]
    public var parts: [ImportedQuestionPart]
    /// The shared wording above a question's parts, keyed by question number.
    public var stems: [Int: String]
    /// Where each question's shared stem is printed.
    public var stemCrops: [Int: [QuestionCrop]]
    public var title: String?
    public var session: String
    public var year: Int
    public var syllabus: String
    public var component: String

    public init(questions: [Int] = [], parts: [ImportedQuestionPart] = [], stems: [Int: String] = [:],
                stemCrops: [Int: [QuestionCrop]] = [:],
                title: String? = nil,
                session: String = "", year: Int = 0, syllabus: String = "", component: String = "") {
        self.questions = questions
        self.parts = parts
        self.stems = stems
        self.stemCrops = stemCrops
        self.title = title
        self.session = session
        self.year = year
        self.syllabus = syllabus
        self.component = component
    }

    public func part(matching ref: String) -> ImportedQuestionPart? {
        let needle = QuestionRef(normalised: ref)
        return parts.first { QuestionRef(normalised: $0.ref) == needle }
    }
}

/// Reads the question itself out of a question paper.
///
/// The paper is the authority on what a part *asks* and how many marks it is
/// worth; the scheme is the authority on what earns them. This parser therefore
/// keeps the `[4]` at the right of every part and ignores the scheme's marks
/// column when the two disagree, because the paper is what the student sat.
public enum QuestionPaperParser {

    private static let marksPattern = "^\\[(?:Total: )?(\\d{1,3})\\]$"

    /// How far right of the question column a part label may hang.
    private static let partColumnDepth = 50.0

    public static func parse(_ document: ImportedDocument) -> ImportedQuestionPaper {
        var paper = ImportedQuestionPaper()
        let lines = document.content
        guard !lines.isEmpty else { return paper }

        readFrontMatter(lines, into: &paper)

        let questionColumn = questionColumnX(in: lines)
        var currentQuestion = 0
        var currentPart: ImportedQuestionPart?
        var buffer: [String] = []
        var stem: [String] = []
        var wholeQuestionMarks: Int?
        var partsForQuestion = 0
        var seenQuestions: [Int] = []
        var partLines: [ImportedLine] = []
        var stemLines: [ImportedLine] = []

        /// The crop is the lines the part actually occupies, widened to the
        /// question's own column and out to the marks column. Anything between
        /// those lines — the figure, the table, the graph — comes with them,
        /// which is the whole point of showing the paper rather than its words.
        func region(of rows: [ImportedLine]) -> [QuestionCrop] {
            crops(for: rows,
                  left: max(0, questionColumn - 6),
                  right: document.contentWidth - 30)
        }

        func close() {
            guard var part = currentPart else { return }
            currentPart = nil
            let text = MarkSchemeParser.collapseSpaces(buffer.joined(separator: " "))
            buffer = []
            part.crops = region(of: partLines)
            partLines = []
            // A row that is only a label — "(a) (i) Name areas A and B." opens
            // the letter and the sub-part on one line — is not a question anyone
            // answers. Its wording belongs to the parts nested under it.
            guard !text.isEmpty else { return }
            part.text = text
            part.kind = AnswerKindInferrer.kind(for: text)
            paper.parts.append(part)
        }

        /// Finish a question block. The stem belongs to the question, not to any
        /// one part — but a question printed without lettered parts is answered
        /// as a whole, and then the stem is the question.
        func closeQuestion() {
            close()
            guard currentQuestion != 0 else { return }
            if partsForQuestion == 0, !stem.isEmpty {
                let text = MarkSchemeParser.collapseSpaces(stem.joined(separator: " "))
                paper.parts.append(ImportedQuestionPart(ref: QuestionRef(question: currentQuestion, levels: []).canonical,
                                                        text: text,
                                                        marks: wholeQuestionMarks,
                                                        page: 0,
                                                        kind: AnswerKindInferrer.kind(for: text),
                                                        crops: region(of: stemLines)))
            } else {
                paper.stems[currentQuestion] = MarkSchemeParser.collapseSpaces(stem.joined(separator: " "))
                paper.stemCrops[currentQuestion] = region(of: stemLines)
            }
            stem = []
            stemLines = []
            wholeQuestionMarks = nil
            partsForQuestion = 0
        }

        for line in lines {
            guard !line.segments.isEmpty else { continue }
            var text = withoutRules(line.text)
            var x = line.x
            guard !text.isEmpty else { continue }

            // A question number in the question column opens a block, but only
            // when it continues the run — papers number 1, 2, 3 and nothing
            // else on the sheet does. The number is printed at the top of every
            // page a question carries on with, and on such a line the first
            // part of the question often starts on that same row: "2  (a) …".
            // The number is cut off the line text rather than read from a
            // segment, because on a question with no part label — the last,
            // essay-style question does this — the number sits so close to its
            // own wording that the two are one run of words.
            if abs(line.x - questionColumn) <= 3, let number = leadingNumber(text),
               currentQuestion == 0 || number.value == currentQuestion + 1 {
                closeQuestion()
                currentQuestion = number.value
                if !seenQuestions.contains(number.value) { seenQuestions.append(number.value) }
                text = number.rest
                x = line.segments.dropFirst().first?.x ?? line.x
                if text.isEmpty { continue }
            }

            // A lone number in the question column that does not continue the
            // run is the paper printing the current question's number again at
            // the top of the next page. It opens nothing and asks nothing, and
            // appending it would put a bare "5" at the head of the part beside
            // it — which the marking engine then reads as part of the question.
            if abs(line.x - questionColumn) <= 3, leadingNumber(text)?.rest.isEmpty == true {
                continue
            }

            // "(a)" / "(ii)" opening a part, in the part column rather than in
            // the middle of a sentence. The label is read off the start of the
            // line rather than from one segment, because a part label is often
            // set so close to its own question text that the two are one run of
            // words. A row may carry two — "(a) (i) Name areas A and B." — so
            // the labels are taken until the row runs out of them, and the
            // innermost one is the part being opened. The band is wide because
            // the printed indents step out: letters hang at the part column,
            // roman sub-labels sit at the x of the body text they introduce.
            var opened = false
            while let label = partLabel(text), currentQuestion != 0,
                  opened || (x >= questionColumn - 3 && x <= questionColumn + partColumnDepth) {
                let ref = nextRef(for: label.found, after: currentPart?.ref, question: currentQuestion)
                close()
                partLines = [line]
                partsForQuestion += 1
                currentPart = ImportedQuestionPart(ref: ref.canonical, text: "",
                                                   marks: marksIn(text, width: document.contentWidth),
                                                   page: line.page)
                text = label.rest
                opened = true
            }

            if let value = marksIn(text, width: document.contentWidth) {
                let withoutMark = removingMarksToken(text)
                // A row that is only the printed writing space and its [N] adds
                // marks, not height: including it would stretch the question
                // image over a page of dotted lines.
                if currentPart != nil {
                    currentPart?.marks = value
                    if !withoutMark.isEmpty {
                        buffer.append(withoutMark)
                        partLines.append(line)
                    } else if let previous = partLines.last,
                              previous.page == line.page, line.y - previous.bottom <= 24 {
                        partLines.append(line)
                    }
                } else {
                    // The [N] of a question with no lettered parts.
                    wholeQuestionMarks = value
                    if !withoutMark.isEmpty {
                        stem.append(withoutMark)
                        stemLines.append(line)
                    } else if let previous = stemLines.last,
                              previous.page == line.page, line.y - previous.bottom <= 24 {
                        stemLines.append(line)
                    }
                }
                continue
            }
            if currentPart != nil {
                buffer.append(text)
                partLines.append(line)
            } else if currentQuestion != 0 {
                stem.append(text)
                stemLines.append(line)
            }
        }
        closeQuestion()
        paper.questions = seenQuestions
        return paper
    }

    /// The paper prints "(a)", then under it "(i)" and "(ii)". Reading those
    /// three rows as parts 1, 2 and 3 of the question would lose the structure
    /// the scheme uses, so the level is nested under whatever the row before it
    /// was: a roman under the last letter, a further roman replacing the last
    /// one, and a fresh letter starting again.
    static func nextRef(for label: String, after previous: String?, question: Int) -> QuestionRef {
        guard let previous else { return QuestionRef(question: question, levels: [label]) }
        let prior = QuestionRef(normalised: previous)
        let subLevel = isRoman(label) || label.allSatisfy { $0.isNumber }
        guard subLevel else {
            return QuestionRef(question: prior.question, levels: [label])
        }
        if let last = prior.levels.last, isRoman(last) {
            return QuestionRef(question: prior.question, levels: Array(prior.levels.dropLast()) + [label])
        }
        return QuestionRef(question: prior.question, levels: prior.levels + [label])
    }

    /// The part label a piece of a line opens with, and the wording after it.
    ///
    /// Not read from a segment: "(b)" and its first word are often set so close
    /// together that the line splitter keeps them as one run of words, so the
    /// label is cut off the front of the line text instead.
    static func partLabel(_ text: String) -> (found: String, rest: String)? {
        guard text.first == "(", let close = text.firstIndex(of: ")") else { return nil }
        let inner = text[text.index(after: text.startIndex)..<close]
        guard !inner.isEmpty, inner.count <= 3 else { return nil }
        let label = String(inner).lowercased()
        let singleLetter = label.count == 1 && label.allSatisfy { $0.isLetter }
        let numbered = isRoman(label) || (label.allSatisfy { $0.isNumber } && label.count <= 2)
        guard singleLetter || numbered else { return nil }
        let rest = String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        return (label, rest)
    }

    public static func isRoman(_ text: String) -> Bool {
        ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x"].contains(text.lowercased())
    }

    /// The printed region a run of lines occupies: one crop per page, so a part
    /// that carries on over a page break is two images, one above the other.
    static func crops(for lines: [ImportedLine], left: Double, right: Double) -> [QuestionCrop] {
        var byPage: [Int: [ImportedLine]] = [:]
        for line in lines { byPage[line.page, default: []].append(line) }
        return byPage.keys.sorted().map { page in
            let rows = byPage[page] ?? []
            let top = max(0, (rows.map { $0.y }.min() ?? 0) - 6)
            let bottom = (rows.map { $0.bottom }.max() ?? 0) + 12
            return QuestionCrop(pageNumber: page,
                                rect: [left, top, max(1, right - left), max(1, bottom - top)])
        }
    }

    /// Wording with the printed writing lines taken out: the candidate answers
    /// in Red Ink's box, so the paper's run of dots carries no question.
    private static func withoutRules(_ text: String) -> String {
        text.split(separator: " ", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { !UclesFurniture.isAnswerRule($0) }
            .joined(separator: " ")
    }

    /// The question number a line opens with, and the wording after it.
    ///
    /// Two digits is the most a paper's question number ever is, and the digit
    /// run has to end at a space — otherwise "Fig. 10.1" would read as a
    /// question 10, and "10.1" as two of them.
    static func leadingNumber(_ text: String) -> (value: Int, rest: String)? {
        var digits = ""
        var index = text.startIndex
        while index < text.endIndex, text[index].isNumber, digits.count < 2 {
            digits.append(text[index])
            index = text.index(after: index)
        }
        guard !digits.isEmpty, let value = Int(digits), value > 0,
              index == text.endIndex || text[index] == " " || text[index] == "\t" else { return nil }
        let rest = String(text[index...]).trimmingCharacters(in: .whitespaces)
        return (value, rest)
    }

    /// The left column. A Cambridge paper numbers its questions 1, 2, 3 … in
    /// reading order, and nothing else on the sheet does that: a cover barcode
    /// is a string of unrelated digits, a page number repeats nothing. So the
    /// column is the band whose digits form the longest ascending run, and the
    /// run rule is then applied again while reading, which is what stops a
    /// stray "6" inside a figure from starting question 6.
    private static func questionColumnX(in lines: [ImportedLine]) -> Double {
        var candidates: [(order: Int, x: Double, value: Int)] = []
        for (index, line) in lines.enumerated() {
            // Only a number with wording beside it counts. A page numbered 11,
            // 12, 13 also climbs in reading order, and there are more pages than
            // questions — but a page number stands alone in its margin, while a
            // question number is always followed by the question.
            guard let number = leadingNumber(line.text), !number.rest.isEmpty else { continue }
            candidates.append((index, line.x, number.value))
        }
        guard !candidates.isEmpty else { return 0 }

        var best: (run: Int, members: Int, x: Double)?
        var seenBands = Set<Int>()
        for candidate in candidates {
            let band = Int((candidate.x / 6).rounded(.down))
            guard !seenBands.contains(band) else { continue }
            seenBands.insert(band)
            let inBand = candidates.filter { Int(($0.x / 6).rounded(.down)) == band }
            var run = 0
            var previous = 0
            for entry in inBand {
                if entry.value == previous + 1 { run += 1 }
                previous = entry.value
            }
            let x = inBand.map { $0.x }.min() ?? candidate.x
            let beats = best == nil
                || (run, inBand.count) > (best!.run, best!.members)
                || (run == best!.run && inBand.count == best!.members && x < best!.x)
            if beats { best = (run, inBand.count, x) }
        }
        return best?.x ?? candidates.map { $0.x }.min() ?? 0
    }

    /// The `[4]` a part ends with, when this line carries one.
    static func marksIn(_ text: String, width: Double) -> Int? {
        for segment in text.split(separator: " ").reversed() {
            let token = String(segment)
            if token.range(of: marksPattern, options: .regularExpression) != nil {
                let digits = token.filter { $0.isNumber }
                return Int(digits)
            }
        }
        return nil
    }

    private static func removingMarksToken(_ text: String) -> String {
        let parts = text.split(separator: " ").map(String.init)
        guard let last = parts.last, last.range(of: marksPattern, options: .regularExpression) != nil else {
            return text
        }
        return parts.dropLast().joined(separator: " ")
    }

    private static func readFrontMatter(_ lines: [ImportedLine], into paper: inout ImportedQuestionPaper) {
        // The cover carries "BIOLOGY 9700/41" and "May/June 2024"; both are the
        // paper's identity, and the shelf needs it before the student types it.
        for line in lines.prefix(40) {
            let text = line.text
            if paper.year == 0,
               let stamp = text.range(of: "(May/June|October/November|February/March) \\d{4}",
                                      options: .regularExpression) {
                let pieces = String(text[stamp]).split(separator: " ")
                if let first = pieces.first { paper.session = String(first) }
                if let last = pieces.last { paper.year = Int(last) ?? 0 }
            }
            if paper.syllabus.isEmpty,
               let code = text.range(of: "\\b\\d{4}/\\d{2}\\b", options: .regularExpression) {
                let pieces = String(text[code]).split(separator: "/")
                if pieces.count == 2 {
                    paper.syllabus = String(pieces[0])
                    paper.component = String(pieces[1])
                }
            }
            if paper.title == nil,
               let subject = line.segments.map({ $0.text }).first(where: { ["BIOLOGY", "CHEMISTRY", "PHYSICS"].contains($0) }) {
                paper.title = subject.capitalized
            }
        }
    }
}

/// What the answer box should be, from the verbs the paper uses.
public enum AnswerKindInferrer {
    public static func kind(for text: String) -> AnswerKind {
        let lowered = text.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { lowered.contains($0) } }
        if has(["draw a diagram", "draw the", "complete the diagram", "sketch the graph",
               "plot a graph", "on the graph", "draw the structure", "draw displayed formula"]) {
            return .drawing
        }
        if has(["plan an investigation", "design an experiment", "describe how you could plan"]) {
            return .plan
        }
        if has(["construct the equation", "expression for k", "equilibrium constant", "write the formula"]) {
            return .formula
        }
        if has(["complete the equation", "write an equation", "ionic equation", "half-equation"]) {
            return .equation
        }
        if has(["calculate", "determine the", "compute", "what mass", "what volume", "how many moles"]) {
            return .numeric
        }
        if has(["complete the table", "fill in the table"]) { return .table }
        return .text
    }
}
