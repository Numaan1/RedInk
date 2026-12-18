import SwiftUI
import RedInkCore
import RedInkAI

@main
struct RedInkApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var desk = Desk()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(desk)
                .preferredColorScheme(nil)
                .tint(Ink.inkBlue)
        }
    }
}
