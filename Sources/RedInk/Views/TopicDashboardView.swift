import SwiftUI
import RedInkCore
import RedInkDesk

struct TopicDashboardView: View {
    @Environment(Desk.self) private var desk
    @State private var open: Topic?

    private var mastery: [TopicMastery] { desk.topicRollup() }

    var body: some View {
        NavigationStack {
            Group {
                if mastery.isEmpty {
                    EmptyDesk(text: "Nothing graded yet. Answer a part and the topics it touched start showing up here — weakest first.")
                } else {
                    List {
                        Section {
                            ForEach(mastery) { entry in
                                TopicRow(entry: entry,
                                         missed: desk.missedPoints(for: entry.topic),
                                         isOpen: open == entry.topic) {
                                    withAnimation(.spring(duration: 0.3, bounce: 0.08)) {
                                        open = open == entry.topic ? nil : entry.topic
                                    }
                                }
                            }
                        } header: {
                            VStack(alignment: .leading, spacing: 4) {
                                MarginalLabel(text: "Revise in this order")
                                Text("Only machine-verified marks move a bar. What you ticked yourself is shown separately, so a score you gave yourself never reads as a score the app checked.")
                                    .font(PaperType.body)
                                    .foregroundStyle(Ink.pencil)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.bottom, 6)
                        }
                        .listRowSeparator(.hidden)
                    }
                    .listStyle(.plain)
                    .onPaper()
                }
            }
            .navigationTitle("Topics")
        }
    }
}

private struct TopicRow: View {
    let entry: TopicMastery
    let missed: [MarkingPointResult]
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.topic.title)
                            .font(PaperType.stemSecondary)
                            .foregroundStyle(Ink.graphite)
                        Spacer()
                        Text(headline)
                            .font(PaperType.figures)
                            .foregroundStyle(colour)
                    }

                    Bar(verified: entry.accuracy ?? 0,
                        selfAwarded: total > 0 ? Double(entry.selfEarned) / Double(total) : 0,
                        unclear: total > 0 ? Double(entry.unclearMarks) / Double(total) : 0,
                        measured: entry.isMeasured)

                    HStack(spacing: 6) {
                        Text(footline)
                            .font(PaperType.marginal)
                            .tracking(PaperType.marginalTracking)
                            .foregroundStyle(Ink.pencil)
                        Spacer()
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Ink.hairline)
                    }
                }
            }
            .buttonStyle(.plain)

            if isOpen, !missed.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(missed.prefix(6)) { point in
                        HStack(alignment: .top, spacing: 7) {
                            Text("✗").font(.system(size: 12, design: .serif)).foregroundStyle(Ink.notAwarded)
                            Text(point.statement)
                                .font(PaperType.body)
                                .foregroundStyle(Ink.graphite)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let advice = Advice.line(for: entry, missed: missed) {
                        Text(advice)
                            .font(PaperType.quote)
                            .foregroundStyle(Ink.pencil)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
    }

    private var total: Int { entry.verifiedPossible + entry.selfPossible + entry.unclearMarks }

    private var headline: String {
        guard entry.isMeasured else { return "not graded yet" }
        return "\(entry.verifiedEarned)/\(entry.verifiedPossible)"
    }

    private var footline: String {
        var parts: [String] = []
        if entry.selfEarned > 0 { parts.append("\(entry.selfEarned) you ticked") }
        if entry.unclearMarks > 0 { parts.append("\(entry.unclearMarks) undecided") }
        if parts.isEmpty { parts.append("\(entry.attempts) point\(entry.attempts == 1 ? "" : "s") seen") }
        return parts.joined(separator: " · ")
    }

    private var colour: Color {
        guard let accuracy = entry.accuracy else { return Ink.unresolved }
        if accuracy >= 0.8 { return Ink.awarded }
        if accuracy >= 0.5 { return Ink.graphite }
        return Ink.notAwarded
    }
}

/// The bar is deliberately two materials: the verified part is solid ink, the
/// self-assessed and undecided parts are a paler band, so the eye cannot read a
/// self-tick as a machine-verified mark.
private struct Bar: View {
    let verified: Double
    let selfAwarded: Double
    let unclear: Double
    let measured: Bool

    var body: some View {
        GeometryReader { proxy in
            // The three bands share one width; a topic where the student ticked
            // everything cannot be twice the length of the bar.
            let scale = proxy.size.width
            let v = CGFloat(min(1, max(0, verified)))
            let s = CGFloat(min(1 - v, max(0, selfAwarded)))
            let u = CGFloat(min(1 - v - s, max(0, unclear)))
            HStack(spacing: 1) {
                Rectangle().fill(Ink.awarded.opacity(measured ? 0.85 : 0.25))
                    .frame(width: scale * v)
                Rectangle().fill(Ink.inkBlue.opacity(0.35))
                    .frame(width: scale * s)
                Rectangle().fill(Ink.unresolved.opacity(0.28))
                    .frame(width: scale * u)
                Spacer(minLength: 0)
            }
            .frame(height: 5)
            .background(Ink.hairline.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 2))
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

/// The one place a sentence is composed rather than looked up: the plan promised
/// advice that reads like a teacher, and a topic bar alone does not.
private enum Advice {
    static func line(for entry: TopicMastery, missed: [MarkingPointResult]) -> String? {
        guard let accuracy = entry.accuracy else { return nil }
        let units = missed.filter { isUnitish($0) }.count
        let method = missed.filter { $0.code.hasPrefix("M") }.count

        if units >= 2 {
            return "Almost all of what you lost here was units, not chemistry. Write the unit on the final line of every calculation."
        }
        if method >= 2 && accuracy < 0.5 {
            return "You are landing answers without showing the route. In this paper the method marks are worth as much as the number."
        }
        if accuracy >= 0.8 {
            return "This one is holding. Keep it warm with the odd question rather than a whole session."
        }
        if entry.verifiedPossible == 0 {
            return "Nothing here has been machine-verified yet, so this bar is your own judgement, not the app's."
        }
        return nil
    }

    private static func isUnitish(_ point: MarkingPointResult) -> Bool {
        let text = ((point.reason ?? "") + " " + point.statement).lowercased()
        return text.contains("unit")
    }
}
