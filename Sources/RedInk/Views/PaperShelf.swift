import SwiftUI
import UniformTypeIdentifiers
import RedInkCore
import RedInkDesk

struct PaperShelf: View {
    @Environment(Desk.self) private var desk
    @State private var showImporter = false
    @State private var showPDFImport = false
    @State private var showImportChoice = false
    @State private var importMessage: String?
    @State private var pendingDelete: LoadedPaper?

    /// The debugger, switched on from the shelf and nowhere else: it changes what
    /// Mark shows on every part, so it should be a deliberate switch with the papers
    /// in front of you, not a setting buried three pages deep.
    @AppStorage("redink.debug") private var debugMode = false
    @State private var shelfWidth: CGFloat = 0

    /// The largest width a paper card should stretch to. On iPhone it fills the
    /// row; on iPad it caps so cards don't read as billboard-wide.
    private var maxCardWidth: CGFloat { 560 }

    var body: some View {
        NavigationStack {
            List {
                if !desk.papers.quarantined.isEmpty {
                    QuarantineNotice(items: desk.papers.quarantined)
                }

                ForEach(desk.papers.papers) { loaded in
                    NavigationLink(value: loaded.id) {
                        PaperTile(
                            loaded: loaded,
                            progress: desk.results.progress(loaded.id),
                            availableWidth: shelfWidth,
                            maxWidth: maxCardWidth
                        )
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: Spacing.page, bottom: 7, trailing: Spacing.page))
                    .listRowSeparator(.hidden)
                    .paperRow()
                    .swipeActions {
                        Button("Re-mark") { desk.reMark(loaded) }
                            .tint(Ink.inkBlue)
                        if !loaded.paper.isBundled {
                            Button("Delete", role: .destructive) { pendingDelete = loaded }
                        }
                    }
                }

                ImportTile { showImportChoice = true }
            }
            .listStyle(.plain)
            .onPaper()
            .navigationTitle("Red Ink")
            .safeAreaInset(edge: .bottom) {
                // Keeps the final card fully reachable above the tab bar,
                // including under iOS Liquid Glass tab-bar behaviour.
                Color.clear.frame(height: Spacing.l)
            }
            .readWidth { shelfWidth = $0 }
            .navigationDestination(for: UUID.self) { id in
                if let loaded = desk.paper(id) {
                    QuestionIndexView(loaded: loaded)
                } else {
                    // Reachable if the file goes away while the stack still points at
                    // it; a blank page with a back button reads as a crash.
                    EmptyDesk(text: "That paper is no longer on the shelf.")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        debugMode.toggle()
                    } label: {
                        Image(systemName: debugMode ? "ladybug.fill" : "ladybug")
                            .foregroundStyle(debugMode ? Ink.notAwarded : Ink.pencil)
                    }
                    .accessibilityLabel(debugMode ? "Debug trace on" : "Debug trace off")
                    .accessibilityHint(debugMode
                                       ? "Marking will open what the app saw and how it scored it"
                                       : "Marking will open only the mark sheet")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showImportChoice = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel("Import a paper")
                }
            }
            .confirmationDialog("How are you adding this paper?",
                                isPresented: Binding(
                                    get: { showImportChoice },
                                    set: { if !$0 { showImportChoice = false } }
                                ),
                                titleVisibility: .visible) {
                Button("Two PDFs — the paper and its scheme") {
                    showPDFImport = true
                }
                Button("A .json file already built") {
                    showImporter = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The PDFs come straight from the exam board's site; the importer reads both and builds the paper.")
            }
            .sheet(isPresented: $showPDFImport) {
                ImportPaperSheet { message in
                    importMessage = message
                }
                .environment(desk)
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.json],
                          allowsMultipleSelection: false) { outcome in
                switch outcome {
                case .success(let urls):
                    if let url = urls.first {
                        importMessage = desk.papers.importPaper(from: url)
                        desk.reload()
                    }
                case .failure(let error):
                    importMessage = error.localizedDescription
                }
            }
            .alert("Import", isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )) {
                Button("OK") { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
            .refreshable { desk.reload() }
            .confirmationDialog("Delete this paper from the shelf?",
                                isPresented: Binding(
                                    get: { pendingDelete != nil },
                                    set: { if !$0 { pendingDelete = nil } }
                                ),
                                titleVisibility: .visible) {
                Button("Delete \(pendingDelete?.paper.title ?? "")", role: .destructive) {
                    if let pendingDelete { desk.papers.delete(pendingDelete) }
                    pendingDelete = nil
                }
                Button("Keep it", role: .cancel) { pendingDelete = nil }
            } message: {
                Text("The marks you saved for it stay on the desk.")
            }
        }
    }
}

private struct PaperTile: View {
    let loaded: LoadedPaper
    let progress: PaperProgress
    let availableWidth: CGFloat
    let maxWidth: CGFloat

    private var paper: WrittenPaper { loaded.paper }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(paper.syllabus)/\(paper.component)")
                    .font(PaperType.figures)
                    .foregroundStyle(Ink.inkBlue)
                Text("\(paper.session) \(String(paper.year))")
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
                Spacer()
                if progress.markedPartCount > 0 {
                    Tally(earned: progress.earnedSoFar,
                          available: paper.totalMarks,
                          // Parts still unattempted mean there is no final score yet,
                          // so the paper is not entitled to the red of a refusal.
                          provisional: progress.unresolvedCount > 0
                              || progress.markedPartCount < paper.allParts.count,
                          font: PaperType.tallySmall)
                }
            }

            Text(paper.title)
                .font(PaperType.stemSecondary)
                .foregroundStyle(Ink.graphite)
                .lineLimit(2)

            ProgressBar(done: progress.markedPartCount, total: paper.allParts.count)

            HStack(spacing: Spacing.s) {
                Text("\(paper.questions.count) questions · \(paper.allParts.count) parts · \(paper.totalMarks) marks")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
                Spacer()
                if !loaded.isTrustworthy {
                    Label("\(loaded.errors.count)", systemImage: "exclamationmark.triangle.fill")
                        .font(PaperType.marginal)
                        .foregroundStyle(Ink.notAwarded)
                }
            }
        }
        .padding(Spacing.m)
        .frame(
            maxWidth: availableWidth > 0 ? min(availableWidth, maxWidth) : .infinity,
            alignment: .leading
        )
        .background(Ink.paperRaised)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(loaded.isTrustworthy ? Ink.hairline : Ink.notAwarded.opacity(0.5), lineWidth: 0.5)
        )
    }
}

/// Marks the parts attempted, not the marks earned — a paper half-answered and a
/// paper answered badly are different facts and the shelf should show the first.
private struct ProgressBar: View {
    let done: Int
    let total: Int

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Ink.hairline.opacity(0.6)).frame(height: 2)
                Rectangle().fill(Ink.inkBlue.opacity(0.75))
                    .frame(width: total > 0 ? proxy.size.width * CGFloat(done) / CGFloat(total) : 0, height: 2)
            }
            .frame(height: 2)
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

private struct ImportTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Ink.inkBlue)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add a mark scheme")
                        .font(PaperType.action)
                        .foregroundStyle(Ink.inkBlue)
                    Text("From two PDFs — the question paper and its mark scheme — or a .json file")
                        .font(PaperType.body)
                        .foregroundStyle(Ink.pencil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Ink.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 7, leading: Spacing.page, bottom: 7, trailing: Spacing.page))
        .listRowSeparator(.hidden)
        .paperRow()
    }
}

private struct QuarantineNotice: View {
    let items: [QuarantinedPaper]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label("\(items.count) file\(items.count == 1 ? "" : "s") could not be read",
                  systemImage: "doc.badge.ellipsis")
                .font(PaperType.action)
                .foregroundStyle(Ink.notAwarded)
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(PaperType.figures).foregroundStyle(Ink.graphite)
                    Text(item.reason).font(PaperType.body).foregroundStyle(Ink.pencil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 2)
            }
            Text("Kept, not deleted. Fix the file and pull down to reload.")
                .font(PaperType.body)
                .italic()
                .foregroundStyle(Ink.pencil)
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.notAwarded.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .listRowInsets(EdgeInsets(top: 7, leading: Spacing.page, bottom: 7, trailing: Spacing.page))
        .listRowSeparator(.hidden)
        .paperRow()
    }
}
