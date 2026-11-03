import SwiftUI
import RedInkCore
import RedInkDesk

/// The paper as a marks table — the front page of a mark scheme, not a scoreboard.
struct PaperResultsView: View {
    @Environment(Desk.self) private var desk

    let loaded: LoadedPaper

    @State private var justSealed = false

    private var paper: WrittenPaper { loaded.paper }
    private var progress: PaperProgress { desk.results.progress(paper.id) }
    private var stats: WrittenPaperStats { desk.stats(for: loaded) }

    private var footline: String {
        let saved = desk.results.attempts(for: paper.id)
        if saved.isEmpty {
            return progress.markedPartCount == 0
                ? "Nothing marked yet"
                : "\(progress.markedPartCount) of \(paper.allParts.count) parts marked, not saved"
        }
        return "\(saved.count) sitting\(saved.count == 1 ? "" : "s") saved · latest \(saved.first.map { $0.date.shortStamp } ?? "")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                headline
                marksTable
                if !stats.missedPoints.isEmpty {
                    missed
                }
                if stats.unclearMarks > 0 {
                    unresolved
                }
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Button {
                        seal()
                    } label: {
                        Text(justSealed ? "Saved to the archive" : "Save this sitting")
                    }
                    .buttonStyle(InkButtonStyle(emphasis: .quiet))
                    .disabled(progress.markedPartCount == 0 || justSealed)

                    MarginalLabel(text: footline)
                }
            }
            .padding(.horizontal, Spacing.page)
            .padding(.top, Spacing.m)
            .padding(.bottom, Spacing.xl)
        }
        .background(Ink.paper)
        .onChange(of: progress.markedPartCount) { _, _ in justSealed = false }
        .navigationTitle("Marks")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var headline: some View {
        HStack(alignment: .bottom, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: 2) {
                MarginalLabel(text: "\(paper.syllabus)/\(paper.component) · \(paper.session) \(String(paper.year))")
                Tally(earned: stats.displayedEarned, available: paper.totalMarks,
                      provisional: stats.hasUnresolved)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Chip(text: "\(stats.autoPossible - stats.autoEarned) missed", tone: .notAwarded)
                if stats.unclearMarks > 0 {
                    Chip(text: "\(stats.unclearMarks) to decide", tone: .unresolved)
                }
                Text("\(progress.markedPartCount)/\(paper.allParts.count) parts marked")
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
            }
        }
    }

    /// The marks table, in the order a mark scheme gives it: part, what it asked,
    /// what it paid, what is still the student's to decide.
    private var marksTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.m) {
                MarginalLabel(text: "Part").frame(width: 54, alignment: .leading)
                MarginalLabel(text: "Question").frame(maxWidth: .infinity, alignment: .trailing)
                MarginalLabel(text: "Got").frame(width: 40, alignment: .trailing)
                MarginalLabel(text: "To tick").frame(width: 46, alignment: .trailing)
            }
            .padding(.vertical, 6)
            Rule()

            ForEach(paper.questions) { question in
                ForEach(question.parts) { part in
                    Row(part: part, result: progress.results[part.id])
                    Rule()
                }
            }
        }
    }

    private struct Row: View {
        let part: QuestionPart
        let result: MarkResult?

        var body: some View {
            HStack(spacing: Spacing.m) {
                Text("\(part.label)")
                    .font(PaperType.figures)
                    .foregroundStyle(Ink.graphite)
                    .frame(width: 54, alignment: .leading)

                Text(part.text)
                    .font(PaperType.stemSecondary)
                    .foregroundStyle(Ink.pencil)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                Text(result.map { "\($0.awarded)" } ?? "–")
                    .font(PaperType.figures)
                    .foregroundStyle(colour)
                    .frame(width: 40, alignment: .trailing)

                Text(result.map { "\($0.stats.unclearCount)" } ?? "")
                    .font(PaperType.figures)
                    .foregroundStyle(Ink.unresolved)
                    .frame(width: 46, alignment: .trailing)
            }
            .padding(.vertical, 9)
            .accessibilityElement(children: .combine)
        }

        private var colour: Color {
            guard let result else { return Ink.unresolved }
            return VerdictStyle.tallyColor(earned: result.awarded, available: result.marksAvailable,
                                           provisional: result.stats.isProvisional)
        }
    }

    /// Every not-awarded point in one list, grouped by topic. This list is the
    /// revision plan, so it is the second thing on the page after the marks.
    private var missed: some View {
        let grouped = Dictionary(grouping: stats.missedPoints, by: \.topic)
        let ordered = grouped.keys.sorted { ($0.title < $1.title) }

        return VStack(alignment: .leading, spacing: Spacing.m) {
            MarginalLabel(text: "What to go and fix", color: Ink.notAwarded)
            ForEach(ordered, id: \.self) { topic in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack {
                        Text(topic.title)
                            .font(PaperType.action)
                            .foregroundStyle(Ink.graphite)
                        Spacer()
                        Text("\(grouped[topic]?.count ?? 0) point\((grouped[topic]?.count ?? 0) == 1 ? "" : "s")")
                            .font(PaperType.marginal)
                            .tracking(PaperType.marginalTracking)
                            .foregroundStyle(Ink.pencil)
                    }
                    ForEach(grouped[topic] ?? []) { point in
                        HStack(alignment: .top, spacing: 8) {
                            Text("✗").foregroundStyle(Ink.notAwarded)
                                .font(.system(size: 13, weight: .medium, design: .serif))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(point.statement)
                                    .font(PaperType.stemSecondary)
                                    .foregroundStyle(Ink.graphite)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let reason = point.reason {
                                    Text(reason)
                                        .font(PaperType.body)
                                        .foregroundStyle(Ink.pencil)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(.leading, 2)
                    }
                    Rule()
                }
            }
        }
    }

    /// The one place the app asks for something, so it links straight to the row
    /// that needs the decision.
    private var unresolved: some View {
        let pending = progress.results.values
            .filter { $0.stats.isProvisional }
            .sorted { ($0.questionNumber, $0.partLabel) < ($1.questionNumber, $1.partLabel) }

        return VStack(alignment: .leading, spacing: Spacing.s) {
            MarginalLabel(text: "Still owed a decision", color: Ink.unresolved)
            ForEach(pending) { result in
                NavigationLink(value: PaperRoute.part(paper.id, result.partID)) {
                    HStack(spacing: Spacing.m) {
                        Text("Q\(result.questionNumber)\(result.partLabel)")
                            .font(PaperType.figures)
                            .foregroundStyle(Ink.graphite)
                            .frame(width: 54, alignment: .leading)
                        Text("\(result.stats.unclearCount) mark\(result.stats.unclearCount == 1 ? "" : "s") for you to tick")
                            .font(PaperType.stemSecondary)
                            .foregroundStyle(Ink.pencil)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Ink.pencil)
                    }
                    .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.unresolved.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func seal() {
        let inked = paper.questions
            .flatMap(\.parts)
            .map(\.id)
            .first { desk.drawings.hasInk(for: $0) }
        let thumb = inked.flatMap { desk.drawings.thumbnail(for: $0, name: "\(UUID().uuidString).png") }
        justSealed = desk.results.sealAttempt(for: paper, thumbnail: thumb)
    }
}
