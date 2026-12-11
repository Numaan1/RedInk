import Foundation

/// Everything the app writes lives in Documents, never in the bundle, so a mark
/// scheme can be added by dropping a file without rebuilding.
///
/// `public` rather than `internal`: the desk is its own module so it can run on
/// the host without UIKit, and the app target — outside this public— is one of
/// its readers.
public enum DeskPaths {
    /// `REDINK_DESK_ROOT` points the desk at a scratch folder; that is how the
    /// host-side runner exercises this code without touching a real Documents.
    /// Nothing on a device ever sets it.
    public static var root: URL {
        if let redirect = ProcessInfo.processInfo.environment["REDINK_DESK_ROOT"], !redirect.isEmpty {
            return URL(fileURLWithPath: redirect, isDirectory: true)
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return documents.appending(path: "RedInk")
    }

    public static var papers: URL { root.appending(path: "Papers") }
    public static var assets: URL { root.appending(path: "Assets") }
    public static var drawings: URL { root.appending(path: "AnswerDrawings") }
    public static var results: URL { root.appending(path: "Results") }

    /// One file per sitting, never a section of the results document: a saved
    /// sitting is immutable, and rewriting a whole file to touch one mark would
    /// let any older writer overwrite the history it cannot see.
    public static var sittings: URL { root.appending(path: "Sittings") }

    public static var quarantine: URL { root.appending(path: "Unreadable") }
    public static var thumbnails: URL { root.appending(path: "Thumbnails") }

    public static func ensureFolders() {
        for folder in [root, papers, assets, drawings, results, sittings, quarantine, thumbnails] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    public static func file(_ name: String, in folder: URL) -> URL {
        folder.appending(path: name)
    }
}
