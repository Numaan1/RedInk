import SwiftUI
import PencilKit
import RedInkCore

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
    }

    /// The first stroke on a fresh page cannot re-enter this body on its own, so the
    /// canvas reports it. Everything else is read from the store.
    private var isAnswered: Bool {
        answer.trimmingCharacters(in: .whitespaces).isEmpty == false
            || inkedThisSession
            || desk.drawings.hasInk(for: partID)
    }

    @ViewBuilder
    private func content(_ context: PartContext) -> some View {
        let marked = desk.results.result(for: partID, in: paperID)

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                QuestionCard(part: context.part, question: context.question)

                capture

                if let marked {
                    PreviousMark(result: marked) { sheet = marked }
                }

                Button(action: { submit(context) }) {
                    Text(marked == nil ? "Mark this answer" : "Mark it again")
                }
                .buttonStyle(InkButtonStyle(emphasis: marked == nil ? .primary : .quiet))
                .disabled(!isAnswered)

                footer(context.part)
            }
            .padding(.horizontal, isWide ? Spacing.xl : Spacing.page)
            .padding(.bottom, Spacing.xl)
        }
        .background(Ink.paper)
        .readWidth { width in isWide = width >= 760 }
        .onAppear {
            answer = desk.results.draft(for: partID, in: paperID)
        }
        .sheet(item: $sheet) { result in
            MarkSheetView(openedResult: result, part: context.part)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
        }
    }

    @ViewBuilder
    private var capture: some View {
        if isWide {
            HStack(alignment: .top, spacing: Spacing.l) {
                answerSurface.frame(maxWidth: .infinity)
                inkSurface.frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: Spacing.l) {
                answerSurface
                inkSurface
            }
        }
    }

    private var answerSurface: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack {
                MarginalLabel(text: "Your answer")
                Spacer()
                Picker("Pencil", selection: $mode) {
                    ForEach(CaptureMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .font(PaperType.body)
                .foregroundStyle(Ink.pencil)
            }

            ScribbleField(text: $answer,
                          prompt: "Write or dictate with the Pencil",
                          onCommit: { desk.results.setDraft(answer, for: partID, in: paperID) })
                .frame(minHeight: 92)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .background(Ink.paperRaised)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Ink.inkBlue.opacity(mode == .answer ? 0.55 : 0.18), lineWidth: 1)
                )
                .disabled(mode == .working)
                .onChange(of: answer) { _, new in
                    desk.results.setDraft(new, for: partID, in: paperID)
                }

            if mode == .answer {
                Caption("The canvas is asleep — the Pencil writes here.")
            }
        }
    }

    private var inkSurface: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            MarginalLabel(text: "Working")

            AnswerCanvasView(partID: partID, initialDrawing: desk.drawings.drawing(for: partID)) { newDrawing in
                desk.drawings.save(newDrawing, for: partID)
                inkedThisSession = !newDrawing.strokes.isEmpty
            }
            .frame(height: 300)
            .opacity(mode == .answer ? 0.45 : 1)
            .allowsHitTesting(mode != .answer)

            Caption("Working is saved with your answer. The marker does not read it.")
        }
    }

    private func submit(_ context: PartContext) {
        sheet = desk.mark(paper: context.paper, question: context.question,
                          part: context.part, answer: answer)
    }

    @ViewBuilder
    private func footer(_ part: QuestionPart) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Rule()
            if part.answerKind == .drawing {
                Caption("Drawn answers cannot be marked by machine. The scheme's own row is shown with your marks, and you decide each one.")
            }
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

extension Date {
    var shortStamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, HH:mm"
        return formatter.string(from: self)
    }
}
