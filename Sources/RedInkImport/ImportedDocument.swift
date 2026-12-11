import Foundation

/// One word as the extraction layer saw it: which page it is on and the box it
/// fills, in points from the top left.
///
/// The importer's input is deliberately boxes rather than text. A Cambridge
/// paper carries three columns of information on the same baseline, and the
/// only reliable way to tell "3" in the marks column from "3" as the number of
/// a marking point is where it sits. Every rule in this target therefore reads
/// geometry first and words second.
public struct ImportedWord: Hashable, Sendable {
    public var page: Int
    public var x: Double
    /// The right edge, so the gap to the next word can be measured.
    public var right: Double
    public var y: Double
    /// The bottom edge, so a crop can clear the descenders and the rule under
    /// the last line rather than slice through them.
    public var bottom: Double
    public var text: String

    public init(page: Int, x: Double, right: Double, y: Double, bottom: Double? = nil, text: String) {
        self.page = page
        self.x = x
        self.right = right
        self.y = y
        self.bottom = bottom ?? y + 10
        self.text = text
    }
}

/// A run of words sharing a baseline that are close enough to be one stretch of
/// text. Two segments on one line are two columns.
public struct ImportedSegment: Hashable, Sendable {
    public var x: Double
    public var text: String
}

public struct ImportedLine: Hashable, Sendable {
    public var page: Int
    public var y: Double
    public var bottom: Double
    public var segments: [ImportedSegment]

    public init(page: Int, y: Double, bottom: Double? = nil, segments: [ImportedSegment]) {
        self.page = page
        self.y = y
        self.bottom = bottom ?? y + 12
        self.segments = segments
    }

    public var x: Double { segments.first?.x ?? 0 }
    public var text: String { segments.map { $0.text }.joined(separator: " ") }

    /// The segment that starts at or just left of a column's x, when one does.
    public func segment(near columnX: Double, tolerance: Double) -> ImportedSegment? {
        segments.first { abs($0.x - columnX) <= tolerance }
    }
}

/// A whole extracted file: the words, the lines they form, and the lines that
/// are left once the print furniture is off them.
public struct ImportedDocument: Sendable {
    public var pageWidth: Double
    public var pageHeight: Double
    public var lines: [ImportedLine]
    /// How far right any word reaches. Poppler reports the media box without
    /// applying the page's /Rotate, so a landscape mark scheme comes back with
    /// x values past its stated width; the margin rules need the width the text
    /// actually lives in, which is this.
    public var contentWidth: Double
    public var contentHeight: Double

    /// A4 at the point sizes Cambridge uses. Callers that know the real media
    /// box pass it; the default matches every 9700/9701 paper checked so far.
    public init(words: [ImportedWord], pageWidth: Double = 595, pageHeight: Double = 842) {
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.lines = ImportedDocument.group(words)
        self.contentWidth = max(pageWidth, words.map { $0.right }.max() ?? pageWidth)
        self.contentHeight = max(pageHeight, words.map { $0.y }.max() ?? pageHeight)
    }

    /// Words that share a baseline become one line, and a gap wide enough to be
    /// a column break starts a new segment inside it.
    static func group(_ words: [ImportedWord],
                      baseline: Double = 4.0,
                      columnGap: Double = 12.0) -> [ImportedLine] {
        let sorted = words.sorted {
            if $0.page != $1.page { return $0.page < $1.page }
            if abs($0.y - $1.y) > 0.001 { return $0.y < $1.y }
            return $0.x < $1.x
        }
        var out: [ImportedLine] = []
        var bucket: [ImportedWord] = []
        var bucketPage = -1
        var bucketY = -10_000.0

        func flush() {
            guard !bucket.isEmpty else { return }
            let ordered = bucket.sorted { $0.x < $1.x }
            var segments: [ImportedSegment] = []
            var current = [ordered[0]]
            for word in ordered.dropFirst() {
                let edge = current.reduce(current[0].right) { max($0, $1.right) }
                if word.x - edge > columnGap {
                    segments.append(segment(from: current))
                    current = [word]
                } else {
                    current.append(word)
                }
            }
            segments.append(segment(from: current))
            out.append(ImportedLine(page: ordered[0].page, y: ordered[0].y,
                                    bottom: ordered.map { $0.bottom }.max(), segments: segments))
            bucket = []
        }

        for word in sorted {
            if word.page != bucketPage || abs(word.y - bucketY) > baseline {
                flush()
                bucketPage = word.page
                bucketY = word.y
            }
            bucket.append(word)
        }
        flush()
        return out
    }

    private static func segment(from words: [ImportedWord]) -> ImportedSegment {
        ImportedSegment(x: words.first?.x ?? 0,
                        text: words.map { $0.text }.joined(separator: " "))
    }

    /// Everything the parsers should actually see.
    public var content: [ImportedLine] {
        lines.filter {
            !UclesFurniture.isFurniture($0, pageWidth: contentWidth, pageHeight: contentHeight)
        }
    }

    public var pageCount: Int { lines.map { $0.page }.max() ?? 0 }
}

/// Which column a set of x positions really is.
///
/// Neither the leftmost nor the busiest candidate survives on its own: a cover
/// barcode and the printed page numbers sit further out than any question does,
/// while a mark scheme's numbered marking points sit in a column busier than the
/// references. What is left is the leftmost band the file keeps coming back to —
/// a real column is used repeatedly, an accident of the layout is used once.
enum ColumnMode {
    static func columnX(of xs: [Double], bucket: Double = 6.0, minMembers: Int = 3) -> Double {
        guard !xs.isEmpty else { return 0 }
        var counts: [Int: Int] = [:]
        for x in xs { counts[Int((x / bucket).rounded(.down)), default: 0] += 1 }
        let band = counts.filter { $0.value >= minMembers }.keys.min()
            ?? counts.min(by: { $0.key < $1.key })?.key ?? 0
        let low = Double(band) * bucket
        return xs.filter { $0 >= low - 0.001 && $0 < low + bucket }.min() ?? low
    }
}
