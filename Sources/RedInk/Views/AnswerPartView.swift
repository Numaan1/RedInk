import SwiftUI
import PencilKit
import RedInkCore
import RedInkDesk

/// Where the Pencil goes. The canvas and the text field both want the pen, and
/// which one wins is a device question, not a code question — so the student says.
enum CaptureMode: String, CaseIterable, Identifiable {
    case both = "Both"
    case answer = "Answer"
    case working = "Working"
    var id: String { rawValue }
}

struct PartContext {
    let paper: WrittenPaper
    let question: StructuredQuestion
    let part: QuestionPart
}

/// Which surface the student asked to write on. The two are different instruments —
/// one is the answer, one is ink — so full page has to be told which one to clear
/// everything else away for.
enum FocusSurface {
    case answer
    case ink
}

struct AnswerPartView: View {
    @Environment(Desk.self) private var desk

    let paperID: UUID
    let partID: UUID

    @State private var answer = ""
    @State private var inkedThisSession = false
    @State private var mode: CaptureMode = .both
    @State private var sheet: MarkResult?
    @State private var isWide = false
    @State private var focus: FocusSurface?
    @Environment(\.scenePhase) private var scenePhase

    private var context: PartContext? {
        guard let loaded = desk.paper(paperID),
              let entry = loaded.paper.allParts.first(where: { $0.part.id == partID }) else { return nil }
        return PartContext(paper: loaded.paper, question: entry.question, part: entry.part)
    }

    var body: some View {
        Group {
            if let context {
                if let focus {
                    focusPage(context, focus)
                } else {
                    page(context)
                }
            } else {
                ContentUnavailableCompat(text: "This part is no longer in the paper.")
            }
        }
        .navigationTitle(context.map { "Q\($0.question.number)\($0.part.label)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // Full page means the page: the bar at the top and the shelf at the bottom
        // both take height the Pencil could use.
        .toolbar(focus == nil ? .visible : .hidden, for: .navigationBar)
        .toolbar(focus == nil ? .visible : .hidden, for: .tabBar)
        // Strokes save on every pen lift, so a crash costs one line of ink. The text
        // answer used to cost everything typed since the page was left — backgrounding
        // is the last moment before iOS takes the app away.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { saveDraft() }
        }
        .onAppear { answer = desk.results.draft(for: partID, in: paperID) }
        .onDisappear(perform: saveDraft)
        .onChange(of: partID) { _, _ in
            answer = desk.results.draft(for: partID, in: paperID)
            inkedThisSession = false
            focus = nil
        }
        .sheet(item: $sheet) { result in
            if let context {
                MarkSheetView(openedResult: result, part: context.part)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
            }
        }
    }

    /// The first stroke on a fresh page cannot re-enter this body on its own, so the
    /// canvas reports it. Everything else is read from the store.
    private var hasInk: Bool { inkedThisSession || desk.drawings.hasInk(for: partID) }
    private var hasText: Bool { !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A drawn part is answered in ink, so ink is enough to mark it. Everywhere else
    /// the ink is working, and marking an empty answer only teaches the student that
    /// the app is unfair.
    private func canMark(_ context: PartContext) -> Bool {
        context.part.answerKind == .drawing ? (hasInk || hasText) : hasText
    }

    @ViewBuilder
    private func page(_ context: PartContext) -> some View {
        let marked = desk.results.result(for: partID, in: paperID)

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                QuestionCard(part: context.part, question: context.question)

                capture(context.part)

                if let marked {
                    PreviousMark(result: marked) { sheet = marked }
                }

                Button(action: { submit(context) }) {
                    Text(marked == nil ? markLabel(context.part) : "Mark it again")
                }
                .buttonStyle(InkButtonStyle(emphasis: marked == nil ? .primary : .quiet))
                .disabled(!canMark(context))

                footer(context.part)
            }
            .padding(.horizontal, isWide ? Spacing.xl : Spacing.page)
            .padding(.bottom, Spacing.xl)
        }
        .background(Ink.paper)
        .readWidth { width in isWide = width >= 760 }
    }

    /// Full page: the phone becomes the paper. Everything that is not the surface the
    /// student chose is off the screen, and the strip that replaces the nav bar keeps
    /// only what a hand reaches for mid-answer — Mark, and the way back.
    @ViewBuilder
    private func focusPage(_ context: PartContext, _ surface: FocusSurface) -> some View {
        let marked = desk.results.result(for: partID, in: paperID)
        let drawn = context.part.answerKind == .drawing

        VStack(spacing: 0) {
            HStack(spacing: Spacing.s) {
                Text("Q\(context.question.number)\(context.part.label)")
                    .font(PaperType.figuresLarge)
                    .foregroundStyle(Ink.inkBlue)
                MarksAvailable(marks: context.part.marks)
                MarginalLabel(text: stripName(context.part, surface))
                Spacer(minLength: Spacing.s)

                // Rough work is not an answer, so the page that holds it does not
                // offer to mark one. A drawn part is the exception: there the ink is
                // what gets marked.
                if surface == .answer || drawn {
                    Button(action: { submit(context) }) {
                        Text(marked == nil ? "Mark" : "Again")
                            .opacity(canMark(context) ? 1 : 0.4)
                    }
                    .buttonStyle(StripButton(tone: Ink.inkBlue))
                    .disabled(!canMark(context))
                    .accessibilityHint(canMark(context) ? "Marks this part against the scheme"
                                                        : "Write something first")
                }

                Button { focus = nil } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 15, weight: .medium))
                }
                .buttonStyle(StripButton(tone: Ink.pencil))
                .accessibilityLabel("Leave full page")
            }
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, 7)

            Rule()

            switch surface {
            case .answer:
                ScribbleField(text: $answer,
                              prompt: drawn ? "Anything to add beside the drawing"
                                            : "Write or dictate with the Pencil",
                              onCommit: { desk.results.setDraft(answer, for: partID, in: paperID) },
                              fills: true)
                    .padding(.horizontal, Spacing.page)
                    .padding(.top, Spacing.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Ink.paperRaised.opacity(0.35))

            case .ink:
                AnswerCanvasView(partID: partID,
                                 initialDrawing: desk.drawings.drawing(for: partID),
                                 onInkChanged: { newDrawing in
                    desk.drawings.save(newDrawing, for: partID)
                    inkedThisSession = !newDrawing.strokes.isEmpty
                }, edgeToEdge: true)
            }
        }
        .background(Ink.paper)
    }

    private func stripName(_ part: QuestionPart, _ surface: FocusSurface) -> String {
        switch surface {
        case .answer: return part.answerKind == .drawing ? "Notes" : "Your answer"
        case .ink: return part.answerKind == .drawing ? "Your drawing" : "Working"
        }
    }

    private func markLabel(_ part: QuestionPart) -> String {
        part.answerKind == .drawing ? "Mark my drawing" : "Mark this answer"
    }

    @ViewBuilder
    private func capture(_ part: QuestionPart) -> some View {
        if isWide {
            HStack(alignment: .top, spacing: Spacing.l) {
                answerSurface(part).frame(maxWidth: .infinity)
                inkSurface(part).frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: Spacing.l) {
                answerSurface(part)
                inkSurface(part)
            }
        }
    }

    private func answerSurface(_ part: QuestionPart) -> some View {
        let drawn = part.answerKind == .drawing
        return VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                MarginalLabel(text: drawn ? "Notes" : "Your answer")
                Spacer()
                Picker("Pencil", selection: $mode) {
                    ForEach(CaptureMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .font(PaperType.body)
                .foregroundStyle(Ink.pencil)

                // A drawn part is answered in ink; its text box is a note, and a
                // full page of notes is not something to offer.
                if !drawn {
                    Button { focus = .answer } label: { Text("Full page") }
                        .buttonStyle(StripButton(tone: Ink.pencil))
                        .accessibilityLabel("Write the answer on a full page")
                }
            }

            ScribbleField(text: $answer,
                          prompt: drawn ? "Anything to add beside the drawing" : "Write or dictate with the Pencil",
                          onCommit: { desk.results.setDraft(answer, for: partID, in: paperID) })
                .frame(minHeight: drawn ? 60 : 92)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .background(Ink.paperRaised)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Ink.inkBlue.opacity(mode == .answer ? 0.55 : 0.18), lineWidth: 1)
                )
                .disabled(mode == .working)

            if mode == .answer {
                Caption("The canvas is asleep — the Pencil writes here.")
            }
        }
    }

    private func inkSurface(_ part: QuestionPart) -> some View {
        let drawn = part.answerKind == .drawing
        return VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                MarginalLabel(text: drawn ? "Your drawing" : "Working")
                Spacer()
                Button { focus = .ink } label: { Text("Full page") }
                    .buttonStyle(StripButton(tone: Ink.pencil))
                    .accessibilityLabel("Write on a full page")
            }

            AnswerCanvasView(partID: partID, initialDrawing: desk.drawings.drawing(for: partID)) { newDrawing in
                desk.drawings.save(newDrawing, for: partID)
                inkedThisSession = !newDrawing.strokes.isEmpty
            }
            .frame(height: drawn ? 380 : 300)
            .opacity(mode == .answer ? 0.45 : 1)
            .allowsHitTesting(mode != .answer)

            Caption(drawn
                    ? "Nothing here can be read by machine. Marking this part shows the scheme's rows and you tick the ones you earned."
                    : "Working is saved with your answer. The marker does not read it.")
        }
    }

    private func submit(_ context: PartContext) {
        saveDraft()
        sheet = desk.mark(paper: context.paper, question: context.question,
                          part: context.part, answer: answer)
    }

    /// The draft is written when the page is left, not on every keystroke: keeping it
    /// current means one whole-file rewrite per character otherwise.
    private func saveDraft() {
        desk.results.setDraft(answer, for: partID, in: paperID)
    }

    @ViewBuilder
    private func footer(_ part: QuestionPart) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Rule()
            HStack(spacing: 6) {
                MarginalLabel(text: part.topic.title)
                Spacer()
            }
        }
    }
}

/// The strip's button. Squared and hairline like everything else on the desk, but
/// sized for the top of a page where a thumb arrives, not for a footer.
private struct StripButton: ButtonStyle {
    var tone: Color = Ink.graphite

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PaperType.marginal)
            .tracking(PaperType.marginalTracking)
            .foregroundStyle(tone)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(Ink.hairline, lineWidth: 0.5)
            )
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}

private struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(PaperType.body)
            .foregroundStyle(Ink.pencil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ContentUnavailableCompat: View {
    let text: String
    var body: some View {
        VStack {
            Spacer()
            Text(text)
                .font(PaperType.stem)
                .foregroundStyle(Ink.pencil)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .background(Ink.paper)
    }
}

private struct QuestionCard: View {
    let part: QuestionPart
    let question: StructuredQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text("\(question.number)\(part.label)")
                    .font(PaperType.figuresLarge)
                    .foregroundStyle(Ink.inkBlue)
                Spacer()
                MarksAvailable(marks: part.marks)
            }

            if question.text != part.text {
                Text(question.text)
                    .font(PaperType.stemSecondary)
                    .foregroundStyle(Ink.pencil)
                    .fixedSize(horizontal: false, vertical: true)
                Rule()
            }

            Text(part.text)
                .font(PaperType.stem)
                .lineSpacing(5)
                .foregroundStyle(Ink.graphite)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.paperRaised.opacity(0.55))
        .overlay(alignment: .leading) {
            Rectangle().fill(Ink.marginRule).frame(width: 2)
        }
    }
}

private struct PreviousMark: View {
    let result: MarkResult
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Spacing.m) {
                VerdictMark(verdict: headline)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(VerdictStyle.word(headline)) · \(result.submittedAt.shortStamp)")
                        .font(PaperType.body)
                        .foregroundStyle(Ink.graphite)
                    if let first = result.advice.first {
                        Text(first)
                            .font(PaperType.body)
                            .foregroundStyle(Ink.pencil)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Tally(earned: result.awarded, available: result.marksAvailable,
                      provisional: result.stats.isProvisional, font: PaperType.tallySmall)
            }
            .padding(Spacing.m)
            .background(Ink.paperRaised)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.hairline, lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private var headline: MPVerdict {
        if result.stats.isProvisional { return .unclear }
        return result.awarded == result.marksAvailable ? .earned : .notEarned
    }
}
