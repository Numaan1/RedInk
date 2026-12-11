import Foundation

/// The print furniture every UCLES file carries: running heads, the copyright
/// line, page numbers, "[Turn over".
///
/// These have to go before anything is parsed, because they repeat on every
/// page in the same margin as the content, and a question that begins "5" is
/// indistinguishable from a page numbered 5 once the page break is forgotten.
public enum UclesFurniture {

    /// Text that is furniture wherever it appears. These are distinctive
    /// enough to match as substrings — a marking point does not talk about
    /// Cambridge University Press.
    private static let substrings: [String] = [
        "cambridge international as & a level",
        "cambridge university press",
        "© ucles",
        "© cambridge",
        "[turn ov",
        "www.cambridgeinternational.org",
    ]

    /// Short lines that are furniture only when they are the whole line, so a
    /// real answer that happens to contain the word is not thrown away.
    private static let wholeLines: Set<String> = [
        "published",
        "mark scheme",
        "question paper",
    ]

    public static func isFurniture(_ line: ImportedLine,
                                   pageWidth: Double = 595,
                                   pageHeight: Double = 842) -> Bool {
        let lowered = line.text.lowercased()
        guard !lowered.isEmpty else { return true }

        for phrase in substrings where lowered.contains(phrase) { return true }
        if wholeLines.contains(lowered) { return true }

        // "9700/41" alone on a line, or the syllabus-session stamp
        // "9700/41/M/J/24". Neither is ever a marking point.
        if lowered.hasPrefix("9700/") || lowered.hasPrefix("9701/") { return true }

        // "Page 3 of 15" — the examiner's own pagination.
        if isPageCount(lowered) { return true }

        // "May/June 2024" or "October/November 2024" when it is the whole line
        // or the last segment of a header that is already going.
        if isSessionStamp(lowered) { return true }

        // A bare number standing alone at the very top or foot of the sheet is
        // the printed page number. It need not be out in a margin: Cambridge
        // centres it, and a centred "3" read as question wording puts a stray
        // digit at the end of whichever part happens to be open.
        if isBareMarginNumber(line, pageHeight: pageHeight) { return true }

        // "95615097519"-style barcode digits and the starred form of it.
        let digitsOnly = lowered.filter { !$0.isWhitespace && $0 != "*" && $0 != "/" }
        if digitsOnly.count >= 8, digitsOnly.allSatisfy({ $0.isNumber }) { return true }

        // Dotted and ruled answer lines the student writes on, and the
        // "[Total: 10]" the question paper prints at the foot of a page.
        if isRuleLine(lowered) { return true }
        if lowered.contains("[total:") { return true }

        return false
    }

    /// A line that is only printer's rule: the dotted run an answer is written
    /// across, or a solid underline.
    private static func isRuleLine(_ lowered: String) -> Bool {
        let marks = ruleCharacters
        if lowered.unicodeScalars.allSatisfy({ marks.contains($0) }) { return !lowered.isEmpty }
        return isUnderscoreRun(lowered)
    }

    /// The characters a printed writing line is made of.
    private static let ruleCharacters = CharacterSet(charactersIn: ".-_ …·•  ")

    /// One word of a line, when that word is only the dotted rule the candidate
    /// writes on. The paper's question survives; its blank does not, because the
    /// student writes their answer in Red Ink's own box, not across a print of
    /// dots — and a run of dots would only be noise in the marking engine.
    public static func isAnswerRule(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return text.unicodeScalars.allSatisfy { ruleCharacters.contains($0) }
    }

    private static func isPageCount(_ lowered: String) -> Bool {
        let parts = lowered.split(separator: " ")
        guard parts.count == 4 else { return false }
        return parts[0] == "page" && parts[2] == "of"
            && parts[1].allSatisfy { $0.isNumber } && parts[3].allSatisfy { $0.isNumber }
    }

    private static func isSessionStamp(_ lowered: String) -> Bool {
        lowered == "may/june 2024" || lowered.hasPrefix("may/june ")
            || lowered.hasPrefix("october/november ") || lowered.hasPrefix("february/march ")
    }

    private static func isUnderscoreRun(_ lowered: String) -> Bool {
        !lowered.isEmpty && lowered.allSatisfy { $0 == "_" }
    }

    private static func isBareMarginNumber(_ line: ImportedLine, pageHeight: Double) -> Bool {
        guard line.segments.count == 1, let only = line.segments.first else { return false }
        let value = only.text
        guard !value.isEmpty, value.allSatisfy({ $0.isNumber }), value.count <= 3 else { return false }
        let topBand = line.y < pageHeight * 0.07
        let footBand = line.y > pageHeight * 0.90
        return topBand || footBand
    }
}
