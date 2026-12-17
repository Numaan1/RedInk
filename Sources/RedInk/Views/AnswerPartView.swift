import SwiftUI
import PencilKit
import UIKit
import RedInkCore
import RedInkDesk
import RedInkAI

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
    case split
}

struct AnswerPartView: View {
    @Environment(Desk.self) private var desk

    let paperID: UUID
    let partID: UUID

    @AppStorage("redink.debug") private var debugMode = false

    @State private var answer = ""
    @State private var inkedThisSession = false
    @State private var mode: CaptureMode = .both
    @State private var sheet: MarkResult?
    @State private var trace: DebugTrace?
    @State private var isWide = false
    @State private var focus: FocusSurface?
    @State private var readingInk = false
    @State private var readNote: String?
    /// What the last read put into the answer, so pressing it again replaces its
    /// own work instead of writing the same page twice.
    @State private var transcribed = ""
    /// The last read of this part's ink, and what it came back as when there was
    /// nothing to come back as. Only the debugger shows them.
    @State private var lastReading: HandwritingReader.Reading?
    @State private var lastReadFailure: String?
    /// The page the last read looked at, in shorthand — see `inkSignature`.
    @State private var lastReadSignature = ""
    /// Set when a saved drawing could not be decoded; shown to the student so the
    /// blank canvas is never mistaken for an empty page they drew on.
    @State private var drawingProblem: String?
    @State private var aiFeedback: AIFeedback?
    @State private var isGeneratingAI = false
    @Environment(\.scenePhase) private var scenePhase
    
    private let aiEngine = AIFeedbackEngine()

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
        .onAppear {
            answer = desk.results.draft(for: partID, in: paperID)
            if case .undecodable(_, let reason) = desk.drawings.drawing(for: partID).problem {
                drawingProblem = reason
            }
        }
        .onDisappear(perform: saveDraft)
        .onChange(of: partID) { _, _ in
            answer = desk.results.draft(for: partID, in: paperID)
            inkedThisSession = false
            focus = nil
            readingInk = false
            readNote = nil
            transcribed = ""
            lastReading = nil
            lastReadFailure = nil
            lastReadSignature = ""
            drawingProblem = nil
        }
        .sheet(item: $sheet) { result in
            if let context {
                MarkSheetView(openedResult: result, part: context.part, aiFeedback: aiFeedback)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
            }
        }
        // The debugger's surface, in place of the plain sheet: same mark, plus the
        // page it was read from and the comparison behind every verdict. It carries
        // the mark sheet inside it as a second pane, so nothing is presented over
        // nothing — two presentations on one page is how a tap goes missing.
        .fullScreenCover(item: $trace) { trace in
            if let context {
                DebugSurfaceView(trace: trace, part: context.part)
            }
        }
    }

    /// The first stroke on a fresh page cannot re-enter this body on its own, so the
    /// canvas reports it. Everything else is read from the store.
    private var hasInk: Bool { inkedThisSession || desk.drawings.hasInk(for: partID) }
    private var hasText: Bool { !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A drawn part is answered in ink, so ink is enough to mark it. Everywhere else
    /// the ink is working, and marking an empty answer only teaches the student that
    /// the app is unfair. Debug mode is the exception: there, marking reads the page
    /// first, so ink on the canvas really is an answer waiting to be scored.
    private func canMark(_ context: PartContext) -> Bool {
        if context.part.answerKind == .drawing { return hasInk || hasText }
        return hasText || (debugMode && hasInk)
    }

    @ViewBuilder
    private func page(_ context: PartContext) -> some View {
        let marked = desk.results.result(for: partID, in: paperID)

        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                QuestionCard(paper: context.paper, part: context.part, question: context.question)

                if debugMode {
                    HStack(alignment: .top, spacing: Spacing.s) {
                        MarginalLabel(text: "Trace on", color: Ink.notAwarded)
                        Caption("Marking reads this page's ink first, then opens what it saw and how it scored it.")
                        Spacer(minLength: 0)
                    }
                }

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
                if debugMode {
                    MarginalLabel(text: "Trace", color: Ink.notAwarded)
                }
                Spacer(minLength: Spacing.s)

                // Rough work is not an answer, so the page that holds it does not
                // offer to mark one — until it has been read, when the ink has become
                // an answer. A drawn part is the exception: there the ink is what gets
                // marked.
                if surface == .ink, !drawn {
                    readButton(title: "Read")
                }
                if surface == .answer || surface == .split || drawn || hasText || debugMode {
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
                VStack(spacing: 0) {
                    if let readNote {
                        HStack(spacing: Spacing.s) {
                            Caption(readNote, tone: Ink.graphite)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Spacing.page)
                        .padding(.vertical, 6)

                        Rule()
                    }

                    AnswerCanvasView(partID: partID,
                                     initialDrawing: desk.drawings.drawing(for: partID).drawing,
                                     onInkChanged: { newDrawing in
                        desk.drawings.save(newDrawing, for: partID)
                        inkedThisSession = !newDrawing.strokes.isEmpty
                    }, edgeToEdge: true)
                    if let drawingProblem {
                        Caption(drawingProblem, tone: Ink.notAwarded)
                            .padding(.horizontal, Spacing.page)
                            .padding(.top, 6)
                    }
                }

            case .split:
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        ScrollView {
                            QuestionCard(paper: context.paper, part: context.part, question: context.question)
                                .padding(Spacing.page)
                        }
                        .frame(width: max(280, geometry.size.width * 0.44))

                        Rectangle()
                            .fill(Ink.hairline)
                            .frame(width: 0.5)

                        VStack(spacing: 0) {
                            VStack(alignment: .leading, spacing: Spacing.s) {
                                MarginalLabel(text: "Your answer")
                                ScribbleField(text: $answer,
                                              prompt: "Write or dictate with the Pencil",
                                              onCommit: { desk.results.setDraft(answer, for: partID, in: paperID) },
                                              fills: true)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .padding(.horizontal, Spacing.page)
                                    .padding(.bottom, Spacing.m)
                            }
                            .frame(maxWidth: .infinity, maxHeight: geometry.size.height * 0.42)
                            .background(Ink.paperRaised.opacity(0.35))

                            Rectangle()
                                .fill(Ink.hairline)
                                .frame(height: 0.5)

                            VStack(alignment: .leading, spacing: Spacing.s) {
                                HStack(spacing: Spacing.s) {
                                    MarginalLabel(text: "Working")
                                    Spacer()
                                    if context.part.answerKind != .drawing {
                                        readButton(title: "Read")
                                    }
                                }
                                AnswerCanvasView(partID: partID,
                                                 initialDrawing: desk.drawings.drawing(for: partID).drawing,
                                                 onInkChanged: { newDrawing in
                                    desk.drawings.save(newDrawing, for: partID)
                                    inkedThisSession = !newDrawing.strokes.isEmpty
                                })
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.horizontal, Spacing.page)
                                .padding(.bottom, Spacing.m)

                                if let readNote {
                                    Caption(readNote, tone: Ink.graphite)
                                        .padding(.horizontal, Spacing.page)
                                        .padding(.bottom, Spacing.s)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: geometry.size.height * 0.58)
                        }
                    }
                }
            }
        }
        .background(Ink.paper)
    }

    private func stripName(_ part: QuestionPart, _ surface: FocusSurface) -> String {
        switch surface {
        case .answer: return part.answerKind == .drawing ? "Notes" : "Your answer"
        case .ink: return part.answerKind == .drawing ? "Your drawing" : "Working"
        case .split: return "Question + answer"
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
                    if UIDevice.current.userInterfaceIdiom == .pad {
                        Button {
                            mode = .both
                            focus = .split
                        } label: { Text("Split") }
                            .buttonStyle(StripButton(tone: Ink.pencil))
                            .accessibilityLabel("Show the question beside the answer")
                    }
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
                if !drawn {
                    readButton(title: "Read my writing")
                }
                Button { focus = .ink } label: { Text("Full page") }
                    .buttonStyle(StripButton(tone: Ink.pencil))
                    .accessibilityLabel("Write on a full page")
            }

            AnswerCanvasView(partID: partID,
                             initialDrawing: desk.drawings.drawing(for: partID).drawing) { newDrawing in
                desk.drawings.save(newDrawing, for: partID)
                inkedThisSession = !newDrawing.strokes.isEmpty
            }
            .frame(height: drawn ? 380 : 300)
            .opacity(mode == .answer ? 0.45 : 1)
            .allowsHitTesting(mode != .answer)

            Caption(drawn
                    ? "Nothing here can be read by machine. Marking this part shows the scheme's rows and you tick the ones you earned."
                    : "The marker reads the answer box, not this page. Read my writing puts it there, where you can fix it first.")

            if let readNote {
                Caption(readNote, tone: Ink.graphite)
            }

            if let drawingProblem {
                Caption(drawingProblem, tone: Ink.notAwarded)
            }
        }
    }

    /// The strip's read action. Ink is the instrument the hand actually wants; this
    /// is the one place on the desk where it becomes something the marker can read.
    @ViewBuilder
    private func readButton(title: String) -> some View {
        Button(action: readInk) {
            Text(readingInk ? "Reading…" : title)
                .opacity(hasInk && !readingInk ? 1 : 0.45)
        }
        .buttonStyle(StripButton(tone: Ink.inkBlue))
        .disabled(readingInk || !hasInk)
        .accessibilityHint("Turns the ink on this page into text in your answer")
    }

    /// Reading is asked for, never assumed: it costs a second, and the student is the
    /// one who knows whether the page holds an answer or a diagram. The debugger is
    /// the exception — there, marking with fresh ink on the page reads it first,
    /// because the whole point of the run is to see the pipeline end to end.
    private func readInk() {
        guard !readingInk else { return }
        let result = desk.drawings.drawing(for: partID)
        if case .undecodable(_, let reason) = result.problem {
            drawingProblem = reason
            readNote = reason
            return
        }
        let drawing = result.drawing
        guard !drawing.strokes.isEmpty else {
            readNote = "Nothing is written on this page yet."
            return
        }

        readingInk = true
        readNote = nil

        Task { @MainActor in
            await performRead(on: drawing)
        }
    }

    private func performRead(on drawing: PKDrawing) async {
        let outcome = await HandwritingReader.read(drawing)
        readingInk = false
        let page = signature(of: drawing)
        switch outcome {
        case .success(let reading):
            lastReadFailure = nil
            transcribe(reading, signature: page)
        case .failure(.nothingWritten):
            remember(HandwritingReader.Reading.empty(of: drawing),
                     failure: "That page has no strokes left on it.", signature: page)
            readNote = "That page has no strokes left on it."
        case .failure(.nothingRead(let reading)):
            remember(reading, failure: "There is ink, but the recogniser committed to no words at all.",
                     signature: page)
            readNote = "Nothing could be made into words. Write a little larger and try again."
        }
    }

    /// The page as the reader saw it, kept even when it came back empty — after a bad
    /// read, "what did it see" is the only useful question.
    private func remember(_ reading: HandwritingReader.Reading, failure: String, signature: String) {
        lastReading = reading
        lastReadFailure = failure
        lastReadSignature = signature
    }

    /// Enough to tell that the page has new ink since the last read, without decoding
    /// the drawing twice or comparing megabytes of stroke data.
    private func signature(of drawing: PKDrawing) -> String {
        let bounds = drawing.bounds
        return "\(drawing.strokes.count):\(Int(bounds.width))x\(Int(bounds.height))@\(Int(bounds.minY))"
    }

    private var inkSignature: String {
        signature(of: desk.drawings.drawing(for: partID).drawing)
    }

    /// The transcription lands under whatever is already typed, and a second read
    /// replaces its own last result instead of writing the same page twice. Nothing
    /// is scored from here — the words stay in the editable box, because a misread
    /// "no" should be the student's correction, not the machine's verdict.
    private func transcribe(_ reading: HandwritingReader.Reading, signature: String) {
        var base = answer
        if !transcribed.isEmpty, base.hasSuffix(transcribed) {
            base = String(base.dropLast(transcribed.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        transcribed = reading.text
        answer = base.isEmpty ? reading.text : base + "\n" + reading.text
        desk.results.setDraft(answer, for: partID, in: paperID)

        lastReading = reading
        lastReadSignature = signature

        let uncertain = reading.uncertainLines.count
        if reading.truncated {
            readNote = "Read \(reading.lines) line(s) but the page was long — some handwriting was not transcribed. Scroll the page fully and read again."
        } else if uncertain > 0 {
            readNote = "Read \(reading.lines) line(s); \(uncertain) line(s) are unclear — fix them, then mark."
        } else {
            readNote = "Read \(reading.lines) line(s) into your answer. Check them, then mark."
        }

        // The full-page canvas has no answer box on it, so the words only count once
        // the student can see them.
        if focus == .ink { focus = nil }
    }

    private func submit(_ context: PartContext) {
        saveDraft()

        // Debug mode marks the page, not just the box: if there is ink the reader has
        // not looked at since it last moved, read it first so the trace covers the
        // whole route from the pen to the mark. A drawn part is excluded — there the
        // ink is a diagram, and reading a diagram into the notes box would only
        // teach the student that the trace lies.
        if debugMode, context.part.answerKind != .drawing, hasInk, inkSignature != lastReadSignature {
            readingInk = true
            Task { @MainActor in
                await performRead(on: desk.drawings.drawing(for: partID).drawing)
                recordMark(context)
            }
            return
        }
        recordMark(context)
    }

    private func recordMark(_ context: PartContext) {
        let result = desk.mark(paper: context.paper, question: context.question,
                               part: context.part, answer: answer)
        
        // Generate AI feedback in background (non-blocking)
        if aiEngine.isAvailable, !debugMode {
            isGeneratingAI = true
            Task { @MainActor in
                let ocrText = lastReading?.text.isEmpty == false ? lastReading?.text : nil
                let feedback = await aiEngine.generateFeedback(
                    for: result,
                    paper: context.paper,
                    question: context.question,
                    part: context.part,
                    studentAnswer: answer,
                    ocrText: ocrText
                )
                isGeneratingAI = false
                if let feedback { aiFeedback = feedback }
            }
        }
        
        if debugMode {
            trace = DebugTraceBuilder.build(context,
                                            answer: answer,
                                            reading: lastReading,
                                            readFailure: lastReadFailure,
                                            result: result)
        } else {
            sheet = result
        }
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
    var tone: Color

    init(_ text: String, tone: Color = Ink.pencil) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .font(PaperType.body)
            .foregroundStyle(tone)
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
    let paper: WrittenPaper
    let part: QuestionPart
    let question: StructuredQuestion

    @State private var showsPrintedQuestion = false

    private var printedSource: QuestionPDFSource? {
        QuestionPDFSource(fileName: paper.qpFileName, crops: question.crops + part.crops)
    }

    private var fallbackText: String {
        question.text == part.text ? part.text : question.text + "\n\n" + part.text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text("\(question.number)\(part.label)")
                    .font(PaperType.figuresLarge)
                    .foregroundStyle(Ink.inkBlue)
                Spacer()
                MarksAvailable(marks: part.marks)
            }

            if let source = printedSource, source.isAvailable {
                Button { showsPrintedQuestion = true } label: {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        PrintedQuestionView(source: source) {
                            ExtractedQuestionText(part: part, question: question)
                        }

                        HStack {
                            Spacer()
                            Label("Read full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                                .font(PaperType.body)
                                .foregroundStyle(Ink.inkBlue)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open the printed question full screen")
                .fullScreenCover(isPresented: $showsPrintedQuestion) {
                    FullScreenQuestionView(
                        source: source,
                        title: "Question \(question.number)\(part.label)",
                        fallbackText: fallbackText
                    )
                }
            } else {
                ExtractedQuestionText(part: part, question: question)
            }
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.paperRaised.opacity(0.55))
        .overlay(alignment: .leading) {
            Rectangle().fill(Ink.marginRule).frame(width: 2)
        }
    }
}

private struct ExtractedQuestionText: View {
    let part: QuestionPart
    let question: StructuredQuestion

    var body: some View {
        Group {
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
