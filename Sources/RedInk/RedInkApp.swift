import SwiftUI
import RedInkCore

@main
struct RedInkApp: App {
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
