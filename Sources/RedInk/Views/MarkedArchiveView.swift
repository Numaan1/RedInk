import SwiftUI
import RedInkCore
import RedInkDesk

struct MarkedArchiveView: View {
    @Environment(Desk.self) private var desk

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    EmptyDesk(text: "Nothing saved yet. Mark one or more answers, then open Marks for this paper and choose Save this sitting. You can save a short practice session without finishing the paper.")
                } else {
                    List {
                        ForEach(entries) { attempt in
                            NavigationLink(value: attempt.id) {
                                AttemptRow(attempt: attempt,
                                           image: desk.drawings.thumbnailImage(named: attempt.thumbnail))
                            }
                            .listRowSeparator(.hidden)
                            .paperRow()
                        }
                    }
                    .listStyle(.plain)
                    .onPaper()
                    .navigationDestination(for: UUID.self) { id in
                        if let attempt = entries.first(where: { $0.id == id }) {
                            AttemptDetailView(attempt: attempt)
                        }
                    }
                }
            }
            .navigationTitle("Marked")
        }
    }

    /// Each sitting carries its own marks and its own paper's name, so a saved
    /// attempt reads the same whether or not the file is still on the shelf.
    private var entries: [Attempt] { desk.results.allAttempts() }
}

private struct AttemptRow: View {
    let attempt: Attempt
    let image: UIImage?

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Thumbnail(image: image)

            VStack(alignment: .leading, spacing: 4) {
                Text(attempt.paperTitle)
                    .font(PaperType.stemSecondary)
                    .foregroundStyle(Ink.graphite)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(attempt.revisionLabel)
                    .font(PaperType.marginal)
                    .tracking(PaperType.marginalTracking)
                    .foregroundStyle(Ink.pencil)
                if attempt.unresolved > 0 {
                    Text("\(attempt.unresolved) row(s) left undecided")
                        .font(PaperType.body)
                        .foregroundStyle(Ink.unresolved)
                }
            }

            Spacer()

            Text("\(attempt.marks)/\(attempt.available)")
                .font(PaperType.figuresLarge)
                .foregroundStyle(VerdictStyle.tallyColor(earned: attempt.marks, available: attempt.available,
                                                         provisional: attempt.unresolved > 0))
        }
        .padding(.vertical, 6)
    }
}

/// Your own handwriting, small, next to the number it earned. The point is to
/// recognise the page, not to read it.
private struct Thumbnail: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(3)
            } else {
                ZStack {
                    DotPaperPlaceholder()
                    Image(systemName: "pencil.and.outline")
                        .font(.system(size: 13))
                        .foregroundStyle(Ink.hairline)
                }
            }
        }
        .frame(width: 44, height: 58)
        .background(Ink.paperRaised)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Ink.hairline, lineWidth: 0.5))
        .accessibilityHidden(image == nil)
    }
}

private struct DotPaperPlaceholder: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 8
            while y < size.height {
                var x: CGFloat = 6
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)), with: .color(Ink.hairline))
                    x += 9
                }
                y += 9
            }
        }
        .allowsHitTesting(false)
    }
}

private struct AttemptDetailView: View {
    let attempt: Attempt

    var body: some View {
        List {
            Section {
                Text(attempt.paperTitle)
                    .font(PaperType.stemSecondary)
                    .foregroundStyle(Ink.graphite)
                    .listRowSeparator(.hidden)
            } footer: {
                Text("\(attempt.marks)/\(attempt.available) awarded when this was saved · \(attempt.paperLabel)")
            }
            .paperRow()

            ForEach(attempt.results) { result in
                Section {
                    ForEach(result.pointResults) { point in
                        HStack(alignment: .top, spacing: Spacing.m) {
                            VerdictMark(verdict: point.verdict, size: 15)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(result.questionNumber)\(result.partLabel) · \(point.code)")
                                    .font(PaperType.marginal)
                                    .tracking(PaperType.marginalTracking)
                                    .foregroundStyle(Ink.pencil)
                                Text(point.statement)
                                    .font(PaperType.stemSecondary)
                                    .foregroundStyle(Ink.graphite)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Text("\(point.awarded)")
                                .font(PaperType.figures)
                                .foregroundStyle(point.awarded > 0 ? Ink.awarded : Ink.pencil)
                        }
                        .padding(.vertical, 3)
                    }
                    if let advice = result.advice.first {
                        Text(advice)
                            .font(PaperType.body)
                            .italic()
                            .foregroundStyle(Ink.pencil)
                    }
                } header: {
                    HStack {
                        Text("Q\(result.questionNumber)\(result.partLabel)")
                            .font(PaperType.figures)
                        Spacer()
                        Text("\(result.awarded)/\(result.marksAvailable)")
                            .font(PaperType.figures)
                            .foregroundStyle(VerdictStyle.tallyColor(earned: result.awarded,
                                                                     available: result.marksAvailable,
                                                                     provisional: result.stats.isProvisional))
                    }
                    .padding(.bottom, 2)
                }
                .paperRow()
            }
        }
        .listStyle(.plain)
        .onPaper()
        .navigationTitle(attempt.date.shortStamp)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct EmptyDesk: View {
    let text: String

    var body: some View {
        VStack(spacing: Spacing.m) {
            Image(systemName: "tray")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(Ink.hairline)
            Text(text)
                .font(PaperType.stem)
                .foregroundStyle(Ink.pencil)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.paper)
    }
}
