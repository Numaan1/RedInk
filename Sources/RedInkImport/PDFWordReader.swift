import Foundation

#if canImport(PDFKit)
import PDFKit
#endif

/// Turns a PDF into the word boxes the parsers read.
///
/// On the Linux bench this job belonged to `pdftotext -bbox` and a python
/// post-pass; on the phone there is no poppler. PDFKit is pressed into that
/// service, with two rules learned the hard way: never trust
/// `characterBounds(at:)` — its index space does not match `page.string` on
/// real UCLES papers — and never trust per-word selections on rotated pages,
/// which come back with collapsed widths and displaced baselines. What PDFKit
/// does keep straight is the line: a whole-page selection split by line gives
/// each printed line's exact box and its text. A wide line, though, is often
/// several table columns painted on one baseline, so wide lines are probed
/// with narrow vertical selections to find the true column gaps before their
/// words are laid out in proportion within each column.
#if canImport(PDFKit)
public enum PDFWordReader {

    public enum ReadError: LocalizedError {
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .unreadable(let name): return "\(name) could not be opened as a PDF."
            }
        }
    }

    public static func extract(from url: URL, name: String = "The file") throws -> ImportedDocument {
        guard let pdf = PDFDocument(url: url), pdf.pageCount > 0 else {
            throw ReadError.unreadable(name)
        }

        var words: [ImportedWord] = []
        var pageWidth = 595.0, pageHeight = 842.0

        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            if index == 0 {
                pageWidth = box.width
                pageHeight = box.height
            }
            guard let wholePage = page.selection(for: box) else { continue }

            for lineSelection in wholePage.selectionsByLine() {
                guard let text = lineSelection.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty else { continue }
                let bounds = lineSelection.bounds(for: page)

                for column in columns(of: bounds, on: page) {
                    guard let columnText = page.selection(for: column)?.string?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                          !columnText.isEmpty else { continue }
                    emitWords(columnText, in: column, page: index + 1,
                              top: box.height - column.maxY, bottom: box.height - column.minY,
                              into: &words)
                }
            }
        }

        return ImportedDocument(words: words, pageWidth: pageWidth, pageHeight: pageHeight)
    }

    /// The PDF's text as linear lines, in each page's own reading order.
    ///
    /// The mark scheme's table defeats the geometric path: its pages are
    /// rotated, and PDFKit's "lines" there come back as tall cell bands rather
    /// than printed rows. Its `page.string`, though, walks the table in exactly
    /// the order a row-based grammar wants — reference, marking points, marks —
    /// so the scheme is read from this and the paper from the boxes.
    public static func extractTextLines(from url: URL, name: String = "The file") throws -> [(page: Int, text: String)] {
        guard let pdf = PDFDocument(url: url), pdf.pageCount > 0 else {
            throw ReadError.unreadable(name)
        }
        var lines: [(page: Int, text: String)] = []
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index) else { continue }
            for rawLine in (page.string ?? "").components(separatedBy: .newlines) {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { lines.append((index + 1, trimmed)) }
            }
        }
        return lines
    }

    /// Words across one exact box, in proportion to each word's length.
    private static func emitWords(_ text: String, in bounds: CGRect, page: Int,
                                  top: Double, bottom: Double, into words: inout [ImportedWord]) {
        let tokens = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        let totalUnits = Double(text.count)
        guard totalUnits > 0, !tokens.isEmpty else { return }
        var cursor = Double(bounds.minX)
        let unit = Double(bounds.width) / totalUnits
        for token in tokens {
            let share = Double(token.count) * unit
            words.append(ImportedWord(page: page, x: cursor, right: cursor + share,
                                      y: top, bottom: bottom, text: String(token)))
            cursor += share + unit
        }
    }

    /// A line's box split into the columns of text it actually contains.
    /// A narrow line is one column; a wide one is sliced and probed.
    static func columns(of bounds: CGRect, on page: PDFPage) -> [CGRect] {
        guard bounds.width > columnProbeWidth else { return [bounds] }

        // Coarse pass: which 8pt slices of the line hold glyphs at all.
        let step = 8.0
        var slices: [(x: Double, covered: Bool)] = []
        var x = bounds.minX
        while x < bounds.maxX {
            let rect = CGRect(x: x, y: bounds.minY + 1, width: min(step, bounds.maxX - x),
                              height: bounds.height - 2)
            let covered = page.selection(for: rect)?.string?.contains(where: { !$0.isWhitespace }) ?? false
            slices.append((x, covered))
            x += step
        }
        guard slices.contains(where: \.covered) else { return [bounds] }

        var runs: [(start: Double, end: Double)] = []
        var i = 0
        while i < slices.count {
            guard slices[i].covered else { i += 1; continue }
            let start = refineEdge(page: page, bounds: bounds, from: slices[i].x, toward: .left)
            var last = i
            var j = i + 1
            while j < slices.count {
                if slices[j].covered {
                    last = j
                } else if gapIsEmpty(page: page, bounds: bounds,
                                     from: slices[j].x, to: min(slices[j].x + step, bounds.maxX)) {
                    // An uncovered slice only ends the run if the whole slice
                    // is empty; a hit straddling the boundary keeps it alive.
                } else {
                    break
                }
                j += 1
            }
            let end = refineEdge(page: page, bounds: bounds,
                                 from: min(slices[last].x + step, bounds.maxX), toward: .right)
            if end - start > 1.5 { runs.append((start, end)) }
            i = last + 1
        }
        return runs.map { CGRect(x: $0.start, y: bounds.minY + 0.5,
                                 width: $0.end - $0.start, height: bounds.height - 1) }
    }

    private enum Edge { case left, right }

    /// Binary-search the exact edge of the text at a slice boundary.
    private static func refineEdge(page: PDFPage, bounds: CGRect, from x: Double, toward: Edge) -> Double {
        let travel = 8.0
        var covered = toward == .left ? x : x
        var empty = toward == .left ? x - travel : x + travel
        for _ in 0..<4 {
            let mid = (covered + empty) / 2
            let lo = min(mid, empty), hi = max(mid, empty)
            let rect = CGRect(x: lo, y: bounds.minY + 1, width: max(hi - lo, 0.5),
                              height: bounds.height - 2)
            let hit = page.selection(for: rect)?.string?.contains(where: { !$0.isWhitespace }) ?? false
            if hit { covered = mid } else { empty = mid }
        }
        return toward == .left ? covered : empty
    }

    /// True when a coarse gap holds no text, so a covered slice after it still
    /// belongs to the same column.
    private static func gapIsEmpty(page: PDFPage, bounds: CGRect, from: Double, to: Double) -> Bool {
        guard to > from else { return true }
        let rect = CGRect(x: from, y: bounds.minY + 1, width: to - from, height: bounds.height - 2)
        return !(page.selection(for: rect)?.string?.contains(where: { !$0.isWhitespace }) ?? true)
    }

    /// A line wider than this is a candidate for holding several table columns.
    private static let columnProbeWidth = 220.0
}
#else
/// Stub for Linux host builds — PDFKit is not available.
public enum PDFWordReader {
    public enum ReadError: LocalizedError {
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .unreadable(let name): return "\(name) could not be opened as a PDF."
            }
        }
    }

    public static func extract(from url: URL, name: String = "The file") throws -> ImportedDocument {
        throw ReadError.unreadable(name)
    }

    public static func extractTextLines(from url: URL, name: String = "The file") throws -> [(page: Int, text: String)] {
        throw ReadError.unreadable(name)
    }
}
#endif