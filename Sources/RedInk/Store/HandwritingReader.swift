import Foundation
import PencilKit
import UIKit
import Vision

/// Turns a page of ink into the words the marker can read.
///
/// The answer box already transcribes the Pencil through Scribble, but that only
/// works while the pen is inside a text field. Everything written on the canvas —
/// which is where a hand actually goes when the question is worth three marks — is
/// vector ink, and the marking engine reads text. This is the bridge: rasterise the
/// strokes, hand the page to Vision on the device, and put the words in the answer
/// where the student can fix them before anything is scored.
enum HandwritingReader {

    /// Not only a transcription: the whole page report, so the debug trace can show
    /// which slice produced which line and how sure the recogniser was about it.
    struct Reading {
        let text: String
        let lines: Int
        /// Vision's own opinion of what it read, averaged over the lines, 0…1.
        let confidence: Double
        /// Wall time for rasterising and recognising every slice.
        let elapsed: TimeInterval
        let scale: Double
        let strokes: Int
        /// The ink's bounding box, in the canvas's own coordinates.
        let page: CGRect
        let slices: [Slice]

        /// True when the page held more bands than the reader processed, so some
        /// handwriting was omitted from transcription and the trace. Never set when
        /// every band was read.
        let truncated: Bool
        /// Lines whose individual confidence fell below `lowConfidenceThreshold`. A
        /// high page average can conceal an unreliable line; these are reported
        /// separately so the UI can flag them individually.
        let uncertainLines: [Line]

        /// Below this per-line confidence, a line is treated as unreliable even
        /// when the page average looks acceptable.
        static let lowConfidenceThreshold: Double = 0.45

        /// One pass of the recogniser: a horizontal strip of the page, and the lines
        /// that came out of it.
        struct Slice {
            let index: Int
            let rect: CGRect
            let pixels: CGSize
            /// A thumbnail of what Vision was shown. Kept for the first few slices
            /// only — a full-page bitmap per slice is tens of megabytes for a
            /// debugging screen nobody looks at twice.
            let preview: UIImage?
            let lines: [Line]
        }

        struct Line {
            let text: String
            let confidence: Double
            let slice: Int
            /// Distance down the page, in canvas coordinates.
            let y: CGFloat
        }

        /// A report of a page that yielded nothing to report, so the debugger still
        /// has the geometry it failed on.
        static func empty(of drawing: PKDrawing) -> Reading {
            let boxes = drawing.strokes.map(\.renderBounds)
            let page = boxes.isEmpty ? .zero : boxes.reduce(boxes[0]) { $0.union($1) }
            return Reading(text: "", lines: 0, confidence: 0, elapsed: 0, scale: 0,
                           strokes: drawing.strokes.count, page: page, slices: [],
                           truncated: false, uncertainLines: [])
        }
    }

    enum Failure: Error {
        /// No strokes at all — the page is blank.
        case nothingWritten
        /// Ink, but nothing the recogniser would commit to. The page it looked at
        /// travels with the failure, because after a bad read the first question is
        /// "what did it even see".
        case nothingRead(Reading)
    }

    // MARK: - Tuning

    /// Where a band's pixel width lands. Smaller and a hand-written `1` loses the
    /// serif that separates it from an `l`; larger and the recogniser downscales the
    /// page itself, which is a blur nobody downstream can undo.
    private static let targetWidth: CGFloat = 1200

    /// The tallest slice one recognition pass gets. A whole page of cramped
    /// handwriting read at once is a page of tiny text to the recogniser.
    private static let maxBandPixels: CGFloat = 1500

    /// Slices are cut on the gaps between written lines, so this only ever bounds
    /// how long a page can get before it is split.
    /// A safety valve against pathological pages: an exam answer part almost never
    /// exceeds a few dozen handwritten lines, so 500 bands is far beyond any real
    /// answer. If a page ever exceeds it, OCR reports `truncated` rather than
    /// silently omitting content.
    private static let maxBands = 500

    /// How many slices keep a picture of themselves for the trace.
    private static let maxPreviewSlices = 8

    /// British English, if this device's recogniser has it. A language the engine
    /// cannot serve fails the whole request, so the list is asked rather than
    /// assumed — and if none of them exist, the recogniser's own default is used.
    private static let languages: [String] = {
        let probe = VNRecognizeTextRequest()
        let supported = (try? probe.supportedRecognitionLanguages()) ?? []
        return ["en-GB", "en-US", "en"].filter { supported.contains($0) }
    }()

    // MARK: - Entry point

    static func read(_ drawing: PKDrawing) async -> Result<Reading, Failure> {
        let boxes = drawing.strokes.map(\.renderBounds).filter { $0.width > 1 && $0.height > 1 }
        guard let first = boxes.first else { return .failure(.nothingWritten) }

        let page = boxes.reduce(first) { $0.union($1) }
        guard page.width > 1, page.height > 1 else { return .failure(.nothingWritten) }

        let scale = min(6.0, max(1.0, targetWidth / page.width))
        let allBands = bands(for: boxes, scale: scale)
        let truncated = allBands.count > Self.maxBands
        let bands = Array(allBands.prefix(Self.maxBands))
        let began = DispatchTime.now()

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var lines: [Reading.Line] = []
                var slices: [Reading.Slice] = []
                for (index, band) in bands.enumerated() {
                    guard let ink = paper(drawing.image(from: band, scale: scale)) else { continue }
                    let read = recognise(ink, in: band, slice: index)
                    lines.append(contentsOf: read)
                    slices.append(Reading.Slice(index: index,
                                                rect: band,
                                                pixels: CGSize(width: ink.width, height: ink.height),
                                                preview: index < maxPreviewSlices ? thumbnail(of: ink) : nil,
                                                lines: read))
                }
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1_000_000_000
                let reading = compose(lines,
                                      slices: slices,
                                      strokes: drawing.strokes.count,
                                      page: page,
                                      scale: scale,
                                      elapsed: elapsed,
                                      truncated: truncated)
                continuation.resume(returning: reading.lines == 0
                                            ? .failure(.nothingRead(reading))
                                            : .success(reading))
            }
        }
    }

    // MARK: - Slicing the page

    /// Strokes become lines, lines become slices.
    ///
    /// Cutting on the gaps rather than at a fixed height means a line of writing is
    /// never split in half by the pipeline — a clipped ascender is how a word comes
    /// back as nonsense — and each slice stops halfway to the next line, so the same
    /// sentence cannot be read twice and joined twice.
    private static func bands(for boxes: [CGRect], scale: CGFloat) -> [CGRect] {
        let sorted = boxes.sorted { $0.midY < $1.midY }
        let heights = sorted.map(\.height).sorted()
        let median = heights[heights.count / 2]

        let gap = max(4.0, median * 0.7)
        let tallestLine = max(18.0, median * 2.6)

        var rows: [CGRect] = []
        var row = sorted[0]
        for box in sorted.dropFirst() {
            if box.minY - row.minY > tallestLine || box.minY - row.maxY > gap {
                rows.append(row)
                row = box
            } else {
                row = row.union(box)
            }
        }
        rows.append(row)

        let maxSpan = maxBandPixels / scale
        var bands: [CGRect] = []
        var start = 0
        while start < rows.count {
            var end = start
            while end + 1 < rows.count, rows[end + 1].maxY - rows[start].minY <= maxSpan {
                end += 1
            }

            let top = start == 0 ? rows[start].minY - 8 : (rows[start - 1].maxY + rows[start].minY) / 2
            let bottom = end == rows.count - 1
                ? rows[end].maxY + 8
                : (rows[end].maxY + rows[end + 1].minY) / 2
            let left = rows[start...end].map(\.minX).min() ?? 0
            let right = rows[start...end].map(\.maxX).max() ?? 1

            bands.append(CGRect(x: left - 14, y: top, width: max(1, right - left) + 28,
                                height: max(1, bottom - top)))
            start = end + 1
        }

        return bands
    }

    // MARK: - Rasterising

    /// Ink becomes black on paper.
    ///
    /// The stroke's colour cannot be trusted here: on a dark page graphite resolves
    /// to near-white, and white handwriting composited onto white is an empty image.
    /// Coverage says the same thing in either appearance — where the pen was is the
    /// writing, and where it was not is the paper.
    private static func paper(_ rendered: UIImage) -> CGImage? {
        guard let source = rendered.cgImage else { return nil }
        let width = source.width
        let height = source.height
        guard width > 0, height > 0, width &* height &* 4 < 96_000_000 else { return nil }

        let rowBytes = width * 4
        let count = rowBytes * height
        guard let buffer = malloc(count) else { return nil }
        defer { free(buffer) }

        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: buffer, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: info) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        let pixels = buffer.bindMemory(to: UInt8.self, capacity: count)
        var offset = 0
        while offset < count {
            let covered = min(255, Int(pixels[offset + 3]))
            let shade = UInt8(255 - covered)
            pixels[offset] = shade
            pixels[offset + 1] = shade
            pixels[offset + 2] = shade
            pixels[offset + 3] = 255
            offset += 4
        }

        return context.makeImage()
    }

    /// The same page, small, for a debugging list. The recogniser never sees this.
    private static func thumbnail(of ink: CGImage) -> UIImage? {
        let longest = max(ink.width, ink.height)
        guard longest > 0 else { return nil }
        let factor = min(1.0, 620.0 / Double(longest))
        let size = CGSize(width: max(1, Int(Double(ink.width) * factor)),
                          height: max(1, Int(Double(ink.height) * factor)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.draw(ink, in: CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - Recognising

    private static func recognise(_ image: CGImage, in band: CGRect, slice: Int) -> [Reading.Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        if !languages.isEmpty { request.recognitionLanguages = languages }
        // The page is already cut to a size the recogniser can work at, so this only
        // tells it nothing here is a speck: 0.01 keeps the crop at full resolution
        // while a bigger number would quietly rescale the handwriting away.
        request.minimumTextHeight = 0.01

        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }

        return (request.results ?? []).compactMap { observation in
            guard let top = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            // Vision counts from the bottom left; the canvas counts from the top.
            return Reading.Line(text: top.string,
                                confidence: Double(top.confidence),
                                slice: slice,
                                y: band.minY + (1 - box.midY) * band.height)
        }
    }

    private static func compose(_ lines: [Reading.Line], slices: [Reading.Slice],
                                strokes: Int, page: CGRect, scale: CGFloat,
                                elapsed: TimeInterval, truncated: Bool) -> Reading {
        let ordered = lines
            .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.y < $1.y }
        let total = ordered.reduce(0.0) { $0 + $1.confidence }
        let uncertain = ordered.filter { $0.confidence < Reading.lowConfidenceThreshold }
        return Reading(text: ordered.map(\.text).joined(separator: "\n"),
                       lines: ordered.count,
                       confidence: ordered.isEmpty ? 0 : total / Double(ordered.count),
                       elapsed: elapsed,
                       scale: Double(scale),
                       strokes: strokes,
                       page: page,
                       slices: slices,
                       truncated: truncated,
                       uncertainLines: uncertain)
    }
}
