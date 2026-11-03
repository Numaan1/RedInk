import Foundation
import PencilKit
import RedInkDesk

/// One file per drawing. A long-form canvas is a megabyte of strokes, and
/// re-encoding every stroke into one shared blob on each pen lift is how the
/// Paper 1 trainer made typing stutter — so nothing here goes near UserDefaults.
@Observable
final class DrawingStore {
    /// Deliberately not observed: a read during a body pass must not publish, and
    /// a save must not re-invalidate the canvas that just produced it.
    @ObservationIgnored private var cache: [UUID: PKDrawing] = [:]

    func drawing(for partID: UUID) -> PKDrawing {
        if let cached = cache[partID] { return cached }
        var loaded = PKDrawing()
        let at = url(partID)
        if let data = try? Data(contentsOf: at) {
            if let decoded = try? PKDrawing(data: data) {
                loaded = decoded
            } else {
                // A blank canvas that overwrites an unreadable page loses the work.
                // Move the bytes aside instead.
                let fled = DeskPaths.file("\(partID.uuidString).\(Int(Date().timeIntervalSince1970)).pk",
                                          in: DeskPaths.quarantine)
                try? FileManager.default.moveItem(at: at, to: fled)
            }
        }
        cache[partID] = loaded
        return loaded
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
        let drawing = drawing(for: partID)
        guard !drawing.strokes.isEmpty else { return nil }
        let size = CGSize(width: 132, height: 176)
        let image = drawing.image(from: CGRect(origin: .zero, size: size), scale: 2)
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
