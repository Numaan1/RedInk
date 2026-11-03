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

struct AnswerPartView: View {
    @Environment(Desk.self) private var desk

    let paperID: UUID
    let partID: UUID

    @State private var answer = ""
    @State private var inkedThisSession = false
    @State private var mode: CaptureMode = .both
    @State private var sheet: MarkResult?
    @State private var isWide = false
    @Environment(\.scenePhase) private var scenePhase

    private var context: PartContext? {
        guard let loaded = desk.paper(paperID),
              let entry = loaded.paper.allParts.first(where: { $0.part.id == partID }) else { return nil }
        return PartContext(paper: loaded.paper, question: entry.question, part: entry.part)
    }

    var body: some View {
        Group {
            if let context {
                content(context)
            } else {
                ContentUnavailableCompat(text: "This part is no longer in the paper.")
            }
        }
        .navigationTitle(context.map { "Q\($0.question.number)\($0.part.label)" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // Strokes save on every pen lift, so a crash costs one line of ink. The text
        // answer used to cost everything typed since the page was left — backgrounding
        // is the last moment before iOS takes the app away.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { saveDraft() }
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
    private func content(_ context: PartContext) -> some View {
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
        .onAppear { answer = desk.results.draft(for: partID, in: paperID) }
        .onDisappear(perform: saveDraft)
        .onChange(of: partID) { _, _ in
            answer = desk.results.draft(for: partID, in: paperID)
            inkedThisSession = false
        }
        .sheet(item: $sheet) { result in
            MarkSheetView(openedResult: result, part: context.part)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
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
            MarginalLabel(text: drawn ? "Your drawing" : "Working")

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
