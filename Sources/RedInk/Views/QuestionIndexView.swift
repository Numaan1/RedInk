import SwiftUI
import RedInkCore
import RedInkDesk

enum PaperRoute: Hashable {
    case index(UUID)
    case part(UUID, UUID)
    case results(UUID)
}

/// The map of the paper: every question, every part, and what it is worth.
struct QuestionIndexView: View {
    @Environment(Desk.self) private var desk
    let loaded: LoadedPaper
    @State private var showsUnmarked = false

    private var paper: WrittenPaper { loaded.paper }
    private var progress: PaperProgress { desk.results.progress(paper.id) }
    private var unmarkedCount: Int {
        paper.allParts.filter { progress.results[$0.part.id] == nil }.count
    }

    private func visibleParts(in question: StructuredQuestion) -> [QuestionPart] {
        question.parts.filter { !showsUnmarked || progress.results[$0.id] == nil }
    }

    var body: some View {
        List {
            if !loaded.isTrustworthy {
                TrustWarning(errors: loaded.errors)
                    .paperRow()
            } else if !loaded.warnings.isEmpty {
                TrustWarning(warnings: loaded.warnings)
                    .paperRow()
            }

            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("\(paper.allParts.count - unmarkedCount) of \(paper.allParts.count) parts marked · \(unmarkedCount) remaining")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.pencil)
                Picker("Show parts", selection: $showsUnmarked) {
                    Text("All parts").tag(false)
                    Text("Unmarked").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("partFilter")
            }
            .listRowSeparator(.hidden)
            .paperRow()

            if showsUnmarked && unmarkedCount == 0 {
                Text("Every part has been marked. Open the marks below to review your answers and any undecided points.")
                    .font(PaperType.body)
                    .foregroundStyle(Ink.graphite)
                    .listRowSeparator(.hidden)
                    .paperRow()
            }

            ForEach(paper.questions.filter { !visibleParts(in: $0).isEmpty }) { question in
                Section {
                    ForEach(visibleParts(in: question)) { part in
                        NavigationLink(value: PaperRoute.part(paper.id, part.id)) {
                            PartRow(part: part, result: progress.results[part.id],
                                    drafted: !(progress.drafts[part.id] ?? "").isEmpty
                                        || desk.drawings.hasInk(for: part.id))
                        }
                        .listRowSeparator(.hidden)
                    }
                } header: {
                    QuestionHeader(question: question)
                }
                .paperRow()
            }

            NavigationLink(value: PaperRoute.results(paper.id)) {
                HStack {
                    Text("Marks for this paper")
                        .font(PaperType.action)
                        .foregroundStyle(Ink.inkBlue)
                    Spacer()
                    Tally(earned: progress.earnedSoFar,
                          available: paper.totalMarks,
                          // Nothing has been marked yet, so this is not a final
                          // score and must not take the red of a refusal.
                          provisional: progress.unresolvedCount > 0
                              || progress.markedPartCount < paper.allParts.count,
                          font: PaperType.tallySmall)
                }
                .padding(.vertical, 4)
            }
            .listRowSeparator(.hidden)
            .paperRow()
        }
        .listStyle(.plain)
        .onPaper()
        .navigationTitle("\(paper.syllabus)/\(paper.component)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: PaperRoute.self) { route in
            switch route {
            case .index(let id):
                if let loaded = desk.paper(id) { QuestionIndexView(loaded: loaded) }
            case .part(let paperID, let partID):
                AnswerPartView(paperID: paperID, partID: partID)
            case .results(let id):
                if let loaded = desk.paper(id) { PaperResultsView(loaded: loaded) }
            }
        }
    }
}

private struct QuestionHeader: View {
    let question: StructuredQuestion

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Text("\(question.number)")
                .font(PaperType.figures)
                .foregroundStyle(Ink.graphite)
                .frame(width: 18, alignment: .trailing)
            Text(question.text)
                .font(PaperType.stemSecondary)
                .foregroundStyle(Ink.graphite)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text("[\(question.totalMarks)]")
                .font(PaperType.figures)
                .foregroundStyle(Ink.pencil)
        }
        .padding(.bottom, 2)
    }
}

private struct PartRow: View {
    let part: QuestionPart
    let result: MarkResult?
    let drafted: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(part.label)
                        .font(PaperType.figures)
                        .foregroundStyle(Ink.inkBlue)
                    if let result {
                        VerdictMark(verdict: result.stats.isProvisional ? .unclear
                                            : (result.awarded == result.marksAvailable ? .earned : .notEarned),
                                    size: 13)
                    } else if drafted {
                        Circle().fill(Ink.pencil.opacity(0.5)).frame(width: 5, height: 5)
                    }
                }
                Text(part.text)
                    .font(PaperType.stem)
                    .foregroundStyle(Ink.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(part.answerKind.label)
                    Text("·")
                    Text(part.topic.title)
                }
                .font(PaperType.marginal)
                .tracking(PaperType.marginalTracking)
                .foregroundStyle(Ink.pencil)
            }

            Spacer(minLength: Spacing.s)

            if let result {
                Text("\(result.awarded)/\(result.marksAvailable)")
                    .font(PaperType.figures)
                    .monospacedDigit()
                    .foregroundStyle(headlineColor)
            } else {
                Text("\(part.marks)")
                    .font(PaperType.figures)
                    .foregroundStyle(drafted ? Ink.pencil : Ink.unresolved)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, Spacing.s)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Ink.paperRaised.opacity(result == nil ? 0 : 1))
        )
    }

    private var headlineColor: Color {
        guard let result else { return Ink.pencil }
        return VerdictStyle.tallyColor(earned: result.awarded, available: result.marksAvailable,
                                       provisional: result.stats.isProvisional)
    }
}

private struct TrustWarning: View {
    var errors: [PaperIssue] = []
    var warnings: [PaperIssue] = []

    private var isError: Bool { !errors.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label(title, systemImage: isError ? "exclamationmark.triangle.fill" : "info.circle")
                .font(PaperType.action)
                .foregroundStyle(isError ? Ink.notAwarded : Ink.pencil)
            ForEach(Array((errors + warnings).prefix(4).enumerated()), id: \.offset) { _, issue in
                HStack(alignment: .top, spacing: 6) {
                    Text(issue.severity == .error ? "✗" : "!")
                        .foregroundStyle(isError ? Ink.notAwarded : Ink.unresolved)
                    Text(issue.message)
                        .font(PaperType.body)
                        .foregroundStyle(Ink.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((isError ? Ink.notAwarded : Ink.unresolved).opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var title: String {
        if isError {
            return "This paper cannot be marked fairly"
        }
        return "\(warnings.count) thing\(warnings.count == 1 ? "" : "s") the author should check"
    }
}

extension AnswerKind {
    var label: String {
        switch self {
        case .text: return "written"
        case .numeric: return "calculated"
        case .formula: return "expression"
        case .equation: return "equation"
        case .drawing: return "drawn"
        case .table: return "table"
        case .plan: return "plan"
        }
    }
}
