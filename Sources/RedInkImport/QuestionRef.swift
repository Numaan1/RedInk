import Foundation

/// A question reference in one canonical shape, so "3 (b) (ii)" from the paper
/// and "3(b)(ii)" from the scheme are recognised as the same part.
///
/// The two files are written by different hands on different days: the paper
/// puts a space between the bracketed levels and sometimes a tab, the scheme
/// runs them together and sometimes breaks them over two lines. Only the
/// question number and the sequence of levels survive that, so that is all this
/// keeps.
public struct QuestionRef: Hashable, Sendable, CustomStringConvertible {
    public var question: Int
    /// Lower-cased levels, letters or roman numerals exactly as printed.
    public var levels: [String]

    public init(question: Int, levels: [String]) {
        self.question = question
        self.levels = levels.map { $0.lowercased() }
    }

    public init(normalised text: String) {
        let digitsOnly = text.filter { $0.isNumber }
        question = Int(digitsOnly) ?? 0
        levels = QuestionRef.levelParts(in: text)
    }

    private static func levelParts(in text: String) -> [String] {
        var out: [String] = []
        var scanner = text[text.startIndex...]
        while let open = scanner.firstIndex(of: "(") {
            guard let close = scanner[open...].firstIndex(of: ")") else { break }
            let inner = String(scanner[scanner.index(after: open)..<close])
                .trimmingCharacters(in: .whitespaces)
                .lowercased()
            if !inner.isEmpty { out.append(inner) }
            scanner = scanner[scanner.index(after: close)...]
        }
        return out
    }

    /// What the student and the mark sheet see.
    public var description: String {
        guard !levels.isEmpty else { return "\(question)" }
        return "\(question)" + levels.map { "(\($0))" }.joined()
    }

    public var canonical: String { description }

    /// The part of a reference a paper uses for its sub-heading, e.g. "(b)" or
    /// "(b)(ii)". A whole question has none.
    public var label: String {
        levels.map { "(\($0))" }.joined()
    }

    /// True when this is the parent of, or the same as, another reference:
    /// "3(b)" covers "3(b)(ii)".
    public func covers(_ other: QuestionRef) -> Bool {
        guard other.question == question, other.levels.count >= levels.count else { return false }
        return Array(other.levels.prefix(levels.count)) == levels
    }
}
