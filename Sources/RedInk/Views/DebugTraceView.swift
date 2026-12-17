import SwiftUI
import RedInkCore

/// The debugger's screen: the ink, the words, the scheme, and the comparison.
///
/// Set when debug mode is on and a part is marked, in place of the plain mark sheet —
/// the sheet is still one tap away in the other pane. Every number here is either
/// measured or taken straight from the engine, because a trace that rounds the
/// recogniser's confidence is a trace you can be fooled by.
struct DebugTraceView: View {
    let trace: DebugTrace
    let part: QuestionPart

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                summary
                Rule(inset: Spacing.page)
                inkSection
                Rule(inset: Spacing.page)
                wordsSection
                Rule(inset: Spacing.page)
                comparisonSection
                footnote
            }
            .padding(.top, Spacing.m)
            .padding(.horizontal, Spacing.page)
            .padding(.bottom, Spacing.xl)
        }
        .background(Ink.paper)
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(trace.title)
                    .font(PaperType.figuresLarge)
                    .foregroundStyle(Ink.inkBlue)
                MarksAvailable(marks: part.marks)
                Tally(earned: trace.result.awarded,
                      available: trace.result.marksAvailable,
                      provisional: trace.result.stats.isProvisional,
                      font: PaperType.tallySmall)
                Spacer()
            }

            HStack(spacing: 10) {
                Metric(name: "read", value: trace.reading.map { milliseconds($0.elapsed) } ?? "—")
                Metric(name: "lines", value: "\(trace.reading?.lines ?? 0)")
                Metric(name: "conf", value: trace.reading.map { percent($0.confidence) } ?? "—")
                Metric(name: "slices", value: "\(trace.reading?.slices.count ?? 0)")
                if let uncertain = trace.reading?.uncertainLines.count, uncertain > 0 {
                    Metric(name: "unclear", value: "\(uncertain)", tone: Ink.notAwarded)
                }
            }
            if trace.reading?.truncated == true {
                Text("OCR was truncated: the page held more bands than the reader processed, so some handwriting was not transcribed.")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.notAwarded)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - The ink

    private var inkSection: some View {
        TraceSection(headline: "What the pen wrote", caption: inkCaption) {
            if let reading = trace.reading {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    MachineText("\(reading.strokes) stroke(s) · ink \(Int(reading.page.width))×\(Int(reading.page.height)) pt · scale ×\(String(format: "%.2f", reading.scale)) · \(milliseconds(reading.elapsed))")

                    ForEach(Array(reading.slices.enumerated()), id: \.element.index) { _, slice in
                        SliceBlock(slice: slice)
                        if slice.index < reading.slices.count - 1 { Rule() }
                    }
                }
            } else {
                Text("Nothing was read from ink for this mark. The answer was typed, dictated, or carried over from an earlier read that has since been cleared.")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var inkCaption: String {
        if let failure = trace.readFailure { return failure }
        guard let reading = trace.reading else { return "No read this session" }
        let base = "\(reading.slices.count) slice(s) cut on the gaps between lines, \(reading.lines) line(s) committed to."
        let uncertain = reading.uncertainLines.count
        if uncertain > 0 {
            return "\(base) \(uncertain) line(s) below the confidence threshold."
        }
        return base
    }

    // MARK: - The words

    private var wordsSection: some View {
        TraceSection(headline: "The words the marker used",
                     caption: "Normalising folds case, punctuation and notation; canonicalising maps the vocabulary onto the scheme's.") {
            VStack(alignment: .leading, spacing: Spacing.m) {
                LabeledBlock(name: "In the answer box") {
                    Text(trace.answerUsed.isEmpty ? "— nothing —" : trace.answerUsed)
                        .font(PaperType.quote)
                        .foregroundStyle(Ink.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }

                LabeledBlock(name: "Normalised") {
                    MachineText(trace.normalised.isEmpty ? "—" : trace.normalised)
                }

                LabeledBlock(name: "Canonical") {
                    MachineText(trace.canonical.isEmpty ? "—" : trace.canonical)
                }

                if !trace.tokens.isEmpty {
                    LabeledBlock(name: "Vocabulary found") {
                        FlowTokens(tokens: trace.tokens)
                    }
                }

                LabeledBlock(name: "Clauses compared") {
                    VStack(alignment: .leading, spacing: 5) {
                        if trace.clauses.isEmpty {
                            Text("—")
                                .font(PaperType.body)
                                .foregroundStyle(Ink.pencil)
                        }
                        ForEach(Array(trace.clauses.enumerated()), id: \.offset) { index, clause in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(index + 1)")
                                    .font(PaperType.figures)
                                    .foregroundStyle(Ink.pencil)
                                Text(clause)
                                    .font(PaperType.body)
                                    .foregroundStyle(Ink.graphite)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - The comparison

    private var comparisonSection: some View {
        TraceSection(headline: "How it compared them",
                     caption: "Every wording the scheme offered is tried; the engine awards on the first that matches, or abstains when only part of one is there.") {
            VStack(alignment: .leading, spacing: Spacing.l) {
                ForEach(trace.points) { point in
                    PointBlock(point: point)
                    if point.id != trace.points.last?.id { Rule() }
                }
            }
        }
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Rule(inset: Spacing.page)
            Text("Verdict, marks and evidence are the engine's own. The wording rows below each verdict are the same matcher re-run for display — if they ever disagree with the verdict, the trace is wrong and worth reporting.")
                .font(PaperType.body)
                .foregroundStyle(Ink.pencil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, Spacing.s)
    }

    private func milliseconds(_ seconds: TimeInterval) -> String {
        "\(Int((seconds * 1000).rounded())) ms"
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

// MARK: - Pieces

private struct SliceBlock: View {
    let slice: HandwritingReader.Reading.Slice

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: 8) {
                Text("Slice \(slice.index + 1)")
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.inkBlue)
                Text("\(Int(slice.pixels.width))×\(Int(slice.pixels.height)) px · \(slice.lines.count) line(s)")
                    .font(PaperType.figures)
                    .foregroundStyle(Ink.pencil)
                Spacer()
            }

            if let preview = slice.preview {
                Image(uiImage: preview)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.hairline, lineWidth: 0.5))
                    .accessibilityLabel("Slice \(slice.index + 1) as the recogniser saw it")
            }

            if slice.lines.isEmpty {
                Text("Nothing committed to.")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.notAwarded)
            } else {
                ForEach(Array(slice.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 8) {
                        Text(percent(line.confidence))
                            .font(PaperType.figures)
                            .foregroundStyle(confidenceTone(line.confidence))
                            .frame(width: 42, alignment: .leading)
                        Text(line.text)
                            .font(PaperType.body)
                            .foregroundStyle(Ink.graphite)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// Below half sure is where a misread starts, so it gets the refusal's colour
    /// rather than a note in prose.
    private func confidenceTone(_ value: Double) -> Color {
        if value >= 0.7 { return Ink.awarded }
        if value >= 0.45 { return Ink.unresolved }
        return Ink.notAwarded
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

private struct PointBlock: View {
    let point: DebugTrace.PointTrace

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Text(point.code)
                    .font(PaperType.figuresLarge)
                    .foregroundStyle(Ink.inkBlue)
                Text("\(point.awarded)/\(point.marks)")
                    .font(PaperType.figures)
                    .foregroundStyle(point.awarded > 0 ? Ink.awarded : Ink.pencil)
                VerdictMark(verdict: point.verdict, size: 16)
                Text(VerdictStyle.word(point.verdict))
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(VerdictStyle.color(point.verdict))
                Spacer()
                Text(point.path)
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
            }

            Text(point.statement)
                .font(PaperType.stemSecondary)
                .foregroundStyle(Ink.graphite)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(point.tries) { tryRow in
                TryRow(tryRow: tryRow)
            }

            if let evidence = point.evidence, !evidence.isEmpty {
                DetailLine(name: "Engine keyed on", value: evidence, tone: Ink.inkBlue)
            }
            if let reason = point.reason, !reason.isEmpty {
                DetailLine(name: "Reason", value: reason, tone: Ink.notAwarded)
            }
            if let abstain = point.abstainReason, !abstain.isEmpty {
                DetailLine(name: "Abstained", value: abstain, tone: Ink.unresolved)
            }
            if let row = point.msRowText, !row.isEmpty {
                DetailLine(name: "Scheme row", value: row, tone: Ink.pencil)
            }
            if let notes = point.notes, !notes.isEmpty {
                DetailLine(name: "Examiner note", value: notes, tone: Ink.pencil)
            }
            if !point.ignores.isEmpty {
                DetailLine(name: "Ignored", value: point.ignores.joined(separator: " · "), tone: Ink.pencil)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct TryRow: View {
    let tryRow: DebugTrace.PointTrace.Try

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .top, spacing: 6) {
                Text(glyph)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(tone)
                    .frame(width: 14, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tryRow.wording)
                        .font(PaperType.body)
                        .foregroundStyle(Ink.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subline)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Ink.pencil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, 2)
    }

    private var glyph: String {
        switch tryRow.outcome {
        case .earned: return "✓"
        case .partial: return "~"
        case .opposed: return "!"
        case .absent: return "·"
        }
    }

    private var tone: Color {
        switch tryRow.outcome {
        case .earned: return Ink.awarded
        case .partial: return Ink.unresolved
        case .opposed: return Ink.notAwarded
        case .absent: return Ink.pencil
        }
    }

    private var subline: String {
        var parts: [String] = []
        parts.append(tryRow.isStatement ? "statement" : "accept")
        parts.append(tryRow.outcome.rawValue)
        if !tryRow.required.isEmpty {
            parts.append("wants \(tryRow.required.count): \(tryRow.required.joined(separator: " "))")
        }
        if !tryRow.found.isEmpty { parts.append("found \(tryRow.found.joined(separator: " "))") }
        if !tryRow.missing.isEmpty { parts.append("missing \(tryRow.missing.joined(separator: " "))") }
        if let clause = tryRow.clause, !clause.isEmpty { parts.append("in “\(clause)”") }
        return parts.joined(separator: " · ")
    }
}

private struct TraceSection<Content: View>: View {
    let headline: String
    let caption: String?
    @ViewBuilder let content: () -> Content

    init(headline: String, caption: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.headline = headline
        self.caption = caption
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            MarginalLabel(text: headline, color: Ink.inkBlue)
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LabeledBlock<Content: View>: View {
    let name: String
    @ViewBuilder let content: () -> Content

    init(name: String, @ViewBuilder content: @escaping () -> Content) {
        self.name = name
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name.uppercased())
                .font(PaperType.marginal)
                .tracking(PaperType.marginalTracking)
                .foregroundStyle(Ink.pencil)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MachineText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Ink.graphite)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.paperRaised)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.hairline, lineWidth: 0.5))
            .textSelection(.enabled)
    }
}

/// One fact the engine recorded, with the name it answers to.
private struct DetailLine: View {
    let name: String
    let value: String
    let tone: Color

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(name.uppercased())
                .font(PaperType.marginal)
                .tracking(PaperType.marginalTracking)
                .foregroundStyle(Ink.pencil)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(PaperType.body)
                .foregroundStyle(tone)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

private struct Metric: View {
    let name: String
    let value: String
    var tone: Color = Ink.graphite

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name.uppercased())
                .font(PaperType.marginal)
                .tracking(PaperType.marginalTracking)
                .foregroundStyle(Ink.pencil)
            Text(value)
                .font(PaperType.figures)
                .foregroundStyle(tone)
        }
    }
}

private struct FlowTokens: View {
    let tokens: [String]

    var body: some View {
        // A wrap, not a scroll: the point of the list is to see the whole vocabulary
        // at once and notice which word is missing from it.
        WrappedRow(items: tokens)
    }
}

private struct WrappedRow: View {
    let items: [String]

    var body: some View {
        // Layout is done with a fixed-size grid rather than a custom layout so the
        // trace stays on the primitives the rest of the desk uses.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, token in
                Text(token.replacingOccurrences(of: "_", with: " "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Ink.inkBlue)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ink.inkBlue.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .lineLimit(1)
            }
        }
    }
}

/// The debug surface: the trace, and the mark sheet it came from, in one full screen.
struct DebugSurfaceView: View {
    let trace: DebugTrace
    let part: QuestionPart

    @Environment(\.dismiss) private var dismiss
    @State private var pane = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Pane", selection: $pane) {
                    Text("Trace").tag(0)
                    Text("Marks").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, Spacing.page)
                .padding(.vertical, 7)

                if pane == 0 {
                    DebugTraceView(trace: trace, part: part)
                } else {
                    MarkSheetView(openedResult: trace.result, part: part)
                }
            }
            .background(Ink.paper)
            .navigationTitle("Debug · \(trace.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
