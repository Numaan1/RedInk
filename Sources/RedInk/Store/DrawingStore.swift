import Foundation
import PencilKit
import RedInkDesk

/// One file per drawing. A long-form canvas is a megabyte of strokes, and
/// re-encoding every stroke into one shared blob on each pen lift is how the
/// Paper 1 trainer made typing stutter — so nothing here goes near UserDefaults.
@Observable
final class DrawingStore {
    /// The outcome of loading a saved drawing. The drawing is always usable
    /// (empty when the file could not be decoded) so the student can keep
    /// working, but a non-nil `problem` tells the UI what happened and that the
    /// original bytes were preserved in quarantine.
    public struct DrawingReadResult {
        /// The drawing to show — empty when the saved file could not be decoded.
        public let drawing: PKDrawing
        /// If the saved file could not be decoded, the original has been moved to
        /// quarantine and this describes why. `drawing` is empty in this case.
        public let problem: Problem?
        public enum Problem: Sendable {
            /// The file existed but `PKDrawing(data:)` could not decode it. The
            /// original file was moved to `quarantinedAt`.
            case undecodable(quarantinedAt: URL, reason: String)
        }
    }

    /// Deliberately not observed: a read during a body pass must not publish, and
    /// a save must not re-invalidate the canvas that just produced it.
    @ObservationIgnored private var cache: [UUID: PKDrawing] = [:]

    /// Loads the saved drawing for `partID`. Never presents an apparently-empty
    /// canvas without also reporting why: an undecodable file is moved to
    /// quarantine (preserved, never overwritten) and reported via `problem`.
    public func drawing(for partID: UUID) -> DrawingReadResult {
        if let cached = cache[partID] {
            return DrawingReadResult(drawing: cached, problem: nil)
        }
        let at = url(partID)
        guard let data = try? Data(contentsOf: at) else {
            // No saved drawing yet — not an error, just nothing to show.
            let empty = PKDrawing()
            cache[partID] = empty
            return DrawingReadResult(drawing: empty, problem: nil)
        }
        guard let decoded = try? PKDrawing(data: data) else {
            // The saved file could not be decoded. Move it aside so the student's
            // work is preserved and recoverable, then return an empty canvas
            // with a problem the UI can explain. The original is moved (not
            // copied) so a subsequent save to the original path cannot destroy
            // the only recoverable copy.
            let fled = DeskPaths.file("\(partID.uuidString).\(Int(Date().timeIntervalSince1970)).pk",
                                      in: DeskPaths.quarantine)
            let moved = (try? FileManager.default.moveItem(at: at, to: fled)) != nil
            let reason = moved
                ? "The saved drawing could not be read and has been moved to Quarantined."
                : "The saved drawing could not be read and could not be moved to Quarantined."
            let empty = PKDrawing()
            cache[partID] = empty
            return DrawingReadResult(
                drawing: empty,
                problem: .undecodable(quarantinedAt: fled, reason: reason)
            )
        }
        cache[partID] = decoded
        return DrawingReadResult(drawing: decoded, problem: nil)
    }

    func save(_ drawing: PKDrawing, for partID: UUID) {
        DeskPaths.ensureFolders()
        cache[partID] = drawing
        let data = drawing.dataRepresentation()
        try? data.write(to: url(partID), options: .atomic)
    }

    func clear(_ partID: UUID) {
        cache[partID] = PKDrawing()
        try? FileManager.default.removeItem(at: url(partID))
    }

    /// A page can be asked about far more often than it is opened — the index does it
    /// for every row — so this only looks at the file. Decoding a megabyte of strokes
    /// to answer "is there anything here" is how a list starts to stutter.
    func hasInk(for partID: UUID) -> Bool {
        if let cached = cache[partID] { return !cached.strokes.isEmpty }
        let size = (try? FileManager.default.attributesOfItem(atPath: url(partID).path))?[.size] as? Int
        return (size ?? 0) > Self.emptyPagePayload
    }

    /// An empty drawing is not an absent file: it still writes its header. Anything
    /// longer than that header has a stroke in it.
    private static let emptyPagePayload = PKDrawing().dataRepresentation().count

    /// Small enough to keep, characteristic enough to recognise your own page in
    /// an archive list.
    @discardableResult
    func thumbnail(for partID: UUID, name: String) -> String? {
        let result = drawing(for: partID)
        guard !result.drawing.strokes.isEmpty else { return nil }
        let size = CGSize(width: 132, height: 176)
        let image = result.drawing.image(from: CGRect(origin: .zero, size: size), scale: 2)
        DeskPaths.ensureFolders()
        let url = DeskPaths.file(name, in: DeskPaths.thumbnails)
        guard let data = image.pngData() else { return nil }
        try? data.write(to: url, options: .atomic)
        return name
    }

    func thumbnailImage(named name: String?) -> UIImage? {
        guard let name, let data = try? Data(contentsOf: DeskPaths.file(name, in: DeskPaths.thumbnails)) else { return nil }
        return UIImage(data: data)
    }

    private func url(_ partID: UUID) -> URL {
        DeskPaths.file("\(partID.uuidString).pk", in: DeskPaths.drawings)
    }
}
