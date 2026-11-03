import Foundation

/// Everything the app writes lives in Documents, never in the bundle, so a mark
/// scheme can be added by dropping a file without rebuilding.
///
/// `package` rather than `internal`: the desk is its own module so it can run on
/// the host without UIKit, and the app and the host runners are its only readers.
package enum DeskPaths {
    /// `REDINK_DESK_ROOT` points the desk at a scratch folder; that is how the
    /// host-side runner exercises this code without touching a real Documents.
    /// Nothing on a device ever sets it.
    package static var root: URL {
        if let redirect = ProcessInfo.processInfo.environment["REDINK_DESK_ROOT"], !redirect.isEmpty {
            return URL(fileURLWithPath: redirect, isDirectory: true)
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return documents.appending(path: "RedInk")
    }

    package static var papers: URL { root.appending(path: "Papers") }
    package static var assets: URL { root.appending(path: "Assets") }
    package static var drawings: URL { root.appending(path: "AnswerDrawings") }
    package static var results: URL { root.appending(path: "Results") }

    /// One file per sitting, never a section of the results document: a saved
    /// sitting is immutable, and rewriting a whole file to touch one mark would
    /// let any older writer overwrite the history it cannot see.
    package static var sittings: URL { root.appending(path: "Sittings") }

    package static var quarantine: URL { root.appending(path: "Unreadable") }
    package static var thumbnails: URL { root.appending(path: "Thumbnails") }

    package static func ensureFolders() {
        for folder in [root, papers, assets, drawings, results, sittings, quarantine, thumbnails] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    package static func file(_ name: String, in folder: URL) -> URL {
        folder.appending(path: name)
    }
}
