import Foundation
import RedInkAI

/// AppDelegate for handling iOS lifecycle events that SwiftUI App cannot handle.
/// Specifically handles background URLSession completion.
class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        // Only handle our AI models background session
        guard identifier == "com.chemp1.redink.aimodels.download" else {
            completionHandler()
            return
        }
        // Forward to ModelManager which retains the handler and invokes it
        // after all background delegate events finish.
        ModelManager.shared.handleBackgroundSession(completionHandler: completionHandler)
    }
}