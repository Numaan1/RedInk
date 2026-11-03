import Foundation

/// Everything the app writes lives in Documents, never in the bundle, so a mark
/// scheme can be added by dropping a file without rebuilding.
enum DeskPaths {
    static let root: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return documents.appending(path: "RedInk", soft: false)
    }()

    static let papers = root.appending(path: "Papers")
    static let assets = root.appending(path: "Assets")
    static let drawings = root.appending(path: "AnswerDrawings")
    static let results = root.appending(path: "Results")
    static let quarantine = root.appending(path: "Unreadable")
    static let thumbnails = root.appending(path: "Thumbnails")

    static func ensureFolders() {
        for folder in [root, papers, assets, drawings, results, quarantine, thumbnails] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    static func file(_ name: String, in folder: URL) -> URL {
        folder.appending(path: name)
    }
}

private extension URL {
    func appending(path: String, soft: Bool) -> URL { appending(path: path, directoryHint: .isDirectory) }
}
