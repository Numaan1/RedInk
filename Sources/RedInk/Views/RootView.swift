import SwiftUI
import RedInkCore

struct RootView: View {
    @Environment(Desk.self) private var desk

    var body: some View {
        TabView {
            PaperShelf()
                .tabItem { Label("Papers", systemImage: "doc.on.doc") }

            MarkedArchiveView()
                .tabItem { Label("Marked", systemImage: "checklist") }

            TopicDashboardView()
                .tabItem { Label("Topics", systemImage: "chart.bar.horizontal") }
        }
        .tint(Ink.inkBlue)
        .onAppear { desk.start() }
    }
}
