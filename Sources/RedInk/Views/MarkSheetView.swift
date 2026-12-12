import SwiftUI
import RedInkCore
import RedInkDesk
import RedInkAI

/// The reward screen. One row per marking point, in the scheme's own words, with
/// the mark written in the margin the way a teacher writes it.
struct MarkSheetView: View {
    @Environment(Desk.self) private var desk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The result as it was when the sheet opened. Every read below goes to the
    /// store instead, so ticking a row rewrites the sheet rather than leaving it
    /// showing the marks from before the tick.
    let openedResult: MarkResult
    let part: QuestionPart
    /// Optional AI feedback to display alongside engine results.
    let aiFeedback: AIFeedback?
    
    init(openedResult: MarkResult, part: QuestionPart, aiFeedback: AIFeedback? = nil) {
        self.openedResult = openedResult
        self.part = part
        self.aiFeedback = aiFeedback
    }

    @State private var revealed = false
    @State private var openRow: UUID?
    @State private var celebrate = false
    @State private var shortfall = false
    /// The examiner's wording, one tap for every point instead of one tap each.
    @State private var showsScheme = false

    private var result: MarkResult {
        desk.results.result(for: openedResult.partID, in: openedResult.paperID) ?? openedResult
    }

    private var stats: PartMark { result.stats }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rule(inset: Spacing.page)
            schemeToggle
            rows
            footer
        }
        .background(Ink.paper)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.32)) { revealed = true }
            if result.marksAvailable > 0 {
                if result.awarded == result.marksAvailable {
                    celebrate = true
                } else if result.awarded == 0, stats.unclearCount == 0 {
                    shortfall = true
                }
            }
        }
        .sensoryFeedback(.success, trigger: celebrate)
        .sensoryFeedback(.warning, trigger: shortfall)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                MarginalLabel(text: "Q\(result.questionNumber)\(result.partLabel)")
                Tally(earned: result.awarded, available: result.marksAvailable,
                      provisional: stats.isProvisional)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                if stats.isProvisional {
                    Chip(text: "\(stats.unclearCount) to decide", tone: .unresolved)
                } else if result.marksAvailable > 0, result.awarded == result.marksAvailable {
                    Chip(text: "Full marks", tone: .awarded)
                }
                Text("\(stats.autoEarned) verified")
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
            }
        }
        .padding(.horizontal, Spacing.page)
        .padding(.top, Spacing.l)
        .padding(.bottom, Spacing.m)
    }

    /// One switch for the whole scheme: open, every row shows the examiner's own
    /// line and notes under the verdict; closed, only the marks do.
    private var schemeToggle: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { showsScheme.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: showsScheme ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                Text(showsScheme ? "Hide the examiner's scheme" : "The examiner's scheme")
            }
            .font(PaperType.marginal)
            .tracking(PaperType.marginalTracking)
            .foregroundStyle(Ink.inkBlue)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.page)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsScheme ? "Hides the raw scheme wording under every mark"
                                       : "Shows the raw scheme wording under every mark")
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !result.answerText.isEmpty {
                    AnswerLine(text: result.answerText)
                    Rule(inset: Spacing.page)
                }

                ForEach(Array(result.pointResults.enumerated()), id: \.element.id) { index, point in
                    MarkingPointRow(point: point,
                                    index: index,
                                    revealed: revealed,
                                    reduceMotion: reduceMotion,
                                    isOpen: openRow == point.id || showsScheme,
                                    toggle: {
                                        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12)) {
                                            openRow = openRow == point.id ? nil : point.id
                                        }
                                    },
                                    selfAssess: { earned in assess(point, earned: earned) })
                    Rule(inset: Spacing.page)
                }

                TotalLine(earned: result.awarded, available: result.marksAvailable,
                          provisional: stats.isProvisional,
                          revealed: revealed,
                          index: result.pointResults.count,
                          reduceMotion: reduceMotion)

                if !result.advice.isEmpty {
                    AdviceBlock(lines: result.advice)
                }
                
                if let ai = aiFeedback {
                    AIFeedbackBlock(feedback: ai)
                }
            }
            .padding(.bottom, Spacing.l)
        }
    }

    private var footer: some View {
        VStack(spacing: Spacing.s) {
            Rule(inset: 0)
            Button("Back to the page") { dismiss() }
                .buttonStyle(InkButtonStyle(emphasis: .primary))
                .padding(.horizontal, Spacing.page)
                .padding(.bottom, Spacing.m)
        }
    }

    private func assess(_ point: MarkingPointResult, earned: Bool) {
        desk.selfAssess(markingPointID: point.markingPointID, earned: earned, in: result)
    }
}

private struct MarkingPointRow: View {
    let point: MarkingPointResult
    let index: Int
    let revealed: Bool
    let reduceMotion: Bool
    let isOpen: Bool
    let toggle: () -> Void
    let selfAssess: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text(point.code)
                    .font(PaperType.figures)
                    .foregroundStyle(Ink.pencil)
                    .frame(width: 26, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    Text(point.statement)
                        .font(PaperType.stemSecondary)
                        .foregroundStyle(Ink.graphite)
                        .fixedSize(horizontal: false, vertical: true)

                    if let evidence = point.evidence, !evidence.isEmpty {
                        QuoteLine(text: evidence)
                    }

                    if let reason = point.reason {
                        Text(reason)
                            .font(PaperType.body)
                            .foregroundStyle(Ink.notAwarded)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let abstain = point.abstainReason {
                        Text(abstain)
                            .font(PaperType.body)
                            .foregroundStyle(Ink.unresolved)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: Spacing.s)

                VStack(alignment: .trailing, spacing: 3) {
                    VerdictMark(verdict: point.verdict)
                    Text("\(point.awarded)")
                        .font(PaperType.figures)
                        .foregroundStyle(point.awarded > 0 ? Ink.awarded : Ink.pencil)
                }
                .frame(width: Spacing.verdictColumn, alignment: .trailing)
            }
            .padding(.vertical, 11)
            // The teacher's column rule: on the row, so it survives a three-line statement.
            .overlay(alignment: .trailing) {
                MarginRule().padding(.trailing, Spacing.verdictColumn)
            }
            .padding(.trailing, Spacing.s)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(VerdictStyle.color(point.verdict).opacity(0.55))
                    .frame(width: 2)
                    .opacity(revealed ? 1 : 0)
            }
            .padding(.leading, 2)
            // The row opens on tap, which a VoiceOver swipe never produces. The
            // summary reads as one line and carries the same action; the tick buttons
            // below stay separate elements, because combining them would hide them.
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle() }

            if isOpen {
                SchemeRow(point: point)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if point.verdict == .unclear || point.verdict == .selfAssessed {
                SelfAssessBar(verdict: point.verdict, chosen: point.awarded > 0, selfAssess: selfAssess)
            }
        }
        .padding(.horizontal, Spacing.page)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .opacity(revealed ? 1 : 0)
        .offset(y: revealed ? 0 : 8)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25).delay(Double(index) * 0.045), value: revealed)
    }
}

/// The teacher's mark column, ruled the same way on every line so the eye reads a
/// column of marks rather than a scatter of badges.
private struct MarginRule: View {
    var body: some View {
        Ink.marginRule
            .frame(width: 0.5)
            .accessibilityHidden(true)
    }
}

/// The column closes with the total for the part, under its own rule, the way a
/// marked script is summed up at the foot of the page.
private struct TotalLine: View {
    let earned: Int
    let available: Int
    let provisional: Bool
    let revealed: Bool
    let index: Int
    let reduceMotion: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.m) {
            MarginalLabel(text: provisional ? "Provisional total" : "Total for this part")
            Spacer(minLength: Spacing.s)

            VStack(alignment: .trailing, spacing: 3) {
                Ink.hairline.frame(width: Spacing.verdictColumn - 12, height: 0.5)
                Text("\(earned)/\(available)")
                    .font(PaperType.figuresLarge)
                    .monospacedDigit()
                    .foregroundStyle(colour)
            }
            .frame(width: Spacing.verdictColumn, alignment: .trailing)
        }
        .padding(.vertical, Spacing.m)
        .overlay(alignment: .trailing) {
            MarginRule().padding(.trailing, Spacing.verdictColumn)
        }
        .padding(.trailing, Spacing.s)
        .padding(.leading, 2)
        .padding(.horizontal, Spacing.page)
        .opacity(revealed ? 1 : 0)
        .accessibilityElement(children: .combine)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25).delay(Double(index) * 0.045), value: revealed)
    }

    private var colour: Color {
        VerdictStyle.tallyColor(earned: earned, available: available, provisional: provisional)
    }
}

/// The student's own words, quoted back. This is the line that makes a "not
/// awarded" legible instead of arbitrary.
private struct QuoteLine: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Text("“")
                .font(.system(size: 17, weight: .regular, design: .serif))
                .foregroundStyle(Ink.pencil.opacity(0.6))
            Text(text)
                .font(PaperType.quote)
                .foregroundStyle(Ink.pencil)
                .fixedSize(horizontal: false, vertical: true)
            Text("”")
                .font(.system(size: 17, weight: .regular, design: .serif))
                .foregroundStyle(Ink.pencil.opacity(0.6))
        }
    }
}

/// The words that were graded, quoted back once at the top so the marks always sit
/// next to what earned them.
private struct AnswerLine: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            MarginalLabel(text: "What you wrote", color: Ink.pencil)
            Text(text)
                .font(PaperType.quote)
                .foregroundStyle(Ink.graphite)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Spacing.page)
        .padding(.vertical, Spacing.m)
    }
}

private struct SchemeRow: View {
    let point: MarkingPointResult

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            MarginalLabel(text: "The scheme says", color: Ink.inkBlue)
            Text(point.msRowText ?? point.statement)
                .font(PaperType.stemSecondary)
                .foregroundStyle(Ink.graphite)
                .fixedSize(horizontal: false, vertical: true)
            if let notes = point.notes {
                Text(notes)
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(point.topic.title)
                .font(PaperType.marginal)
                .tracking(PaperType.marginalTracking)
                .foregroundStyle(Ink.pencil)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.inkBlue.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .padding(.bottom, 6)
    }
}

private struct SelfAssessBar: View {
    let verdict: MPVerdict
    let chosen: Bool
    let selfAssess: (Bool) -> Void

    /// The two decisions come first: on a phone, a sentence, a spacer and two pills
    /// in one row is 30pt short of fitting. The reason the machine abstained is
    /// already the line above this one, so nothing is lost by dropping it here.
    var body: some View {
        HStack(spacing: Spacing.s) {
            Button("I got it") { selfAssess(true) }
                .buttonStyle(TickButton(tone: .awarded, on: chosen && verdict != .unclear))
            Button("I didn't") { selfAssess(false) }
                .buttonStyle(TickButton(tone: .notAwarded, on: !chosen && verdict != .unclear))

            if verdict == .selfAssessed {
                Text(chosen ? "You gave yourself this mark" : "You withdrew this mark")
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.bottom, 6)
    }
}

private struct TickButton: ButtonStyle {
    enum Tone { case awarded, notAwarded }
    let tone: Tone
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PaperType.body)
            .foregroundStyle(on ? color : Ink.pencil)
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(color.opacity(on ? 0.14 : 0.05))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(on ? 0.5 : 0.2), lineWidth: 0.5))
            // Two 30pt pills are the only way to settle an unclear mark, so the touch
            // area is grown around the pill rather than making the sheet taller.
            .frame(minWidth: 60, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }

    private var color: Color {
        switch tone {
        case .awarded: return Ink.awarded
        case .notAwarded: return Ink.notAwarded
        }
    }
}

private struct AdviceBlock: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            MarginalLabel(text: "What to do next", color: Ink.inkBlue)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 8) {
                    Text("—").foregroundStyle(Ink.inkBlue).font(PaperType.stemSecondary)
                    Text(line)
                        .font(PaperType.stemSecondary)
                        .foregroundStyle(Ink.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, Spacing.page)
        .padding(.top, Spacing.l)
    }
}

struct Chip: View {
    enum Tone { case awarded, unresolved, notAwarded

        var color: Color {
            switch self {
            case .awarded: return Ink.awarded
            case .unresolved: return Ink.unresolved
            case .notAwarded: return Ink.notAwarded
            }
        }
    }

    let text: String
    let tone: Tone

    var body: some View {
        Text(text)
            .font(PaperType.marginal)
            .tracking(PaperType.marginalTracking)
            .foregroundStyle(tone.color)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .overlay(Capsule().strokeBorder(tone.color.opacity(0.45), lineWidth: 0.5))
    }
}

/// AI Feedback section — shown when AI model is installed and generated feedback.
private struct AIFeedbackBlock: View {
    let feedback: AIFeedback
    
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Rule(inset: Spacing.page)
            
            HStack(spacing: Spacing.s) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Ink.inkBlue)
                MarginalLabel(text: "AI Feedback", color: Ink.inkBlue)
                Text("(Confidence: \(Int(feedback.confidence * 100))%)")
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
            }
            .padding(.horizontal, Spacing.page)
            
            if let overall = feedback.overallComment {
                Text(overall)
                    .font(PaperType.stemSecondary)
                    .foregroundStyle(Ink.graphite)
                    .padding(.horizontal, Spacing.page)
                    .fixedSize(horizontal: false, vertical: true)
            }
            
            if let suggested = feedback.suggestedMarks {
                HStack {
                    Text("Suggested: \(suggested)/\(feedback.perPointFeedback.map { $0.code }.joined(separator: ", "))")
                        .font(PaperType.marginal)
                        .tracking(PaperType.marginalTracking)
                        .foregroundStyle(Ink.inkBlue)
                    Spacer()
                }
                .padding(.horizontal, Spacing.page)
            }
            
            ForEach(feedback.perPointFeedback) { fp in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(fp.code)
                            .font(PaperType.figures)
                            .foregroundStyle(Ink.inkBlue)
                            .frame(width: 26, alignment: .leading)
                        
                        if let agrees = fp.agreesWithEngine {
                            Image(systemName: agrees ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(agrees ? Ink.awarded : Ink.notAwarded)
                                .font(.system(size: 12))
                        }
                    }
                    
                    Text(fp.feedback)
                        .font(PaperType.body)
                        .foregroundStyle(Ink.graphite)
                        .padding(.leading, 32)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    if let evidence = fp.additionalEvidence {
                        HStack(alignment: .top, spacing: 6) {
                            Text("+")
                                .foregroundStyle(Ink.inkBlue)
                            Text(evidence)
                                .font(PaperType.body)
                                .foregroundStyle(Ink.pencil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.leading, 32)
                    }
                }
                .padding(.horizontal, Spacing.page)
                .padding(.vertical, 6)
            }
            
            Text("AI feedback is advisory. Official marks are from the marking engine.")
                .font(PaperType.body)
                .foregroundStyle(Ink.pencil)
                .padding(.horizontal, Spacing.page)
        }
        .padding(.top, Spacing.l)
    }
}
