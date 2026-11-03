import SwiftUI
import RedInkCore

/// The paper ground every screen sits on.
struct PaperBackground: View {
    var body: some View {
        Ink.paper
            .ignoresSafeArea()
            .toolbarBackground(Ink.paper, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

/// A hairline, the way a printed paper rules its columns.
struct Rule: View {
    var inset: CGFloat = 0
    var color: Color = Ink.hairline

    var body: some View {
        color
            .frame(height: 0.5)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

/// The small printed label — an eyebrow, a column head. Never a sentence.
struct MarginalLabel: View {
    let text: String
    var color: Color = Ink.pencil

    var body: some View {
        Text(text.uppercased())
            .font(PaperType.marginal)
            .tracking(PaperType.marginalTracking)
            .foregroundStyle(color)
    }
}

/// The mark a part is worth, pinned where a paper pins it: top right, in brackets.
struct MarksAvailable: View {
    let marks: Int

    var body: some View {
        Text("[\(marks)]")
            .font(PaperType.figures)
            .foregroundStyle(Ink.pencil)
            .accessibilityLabel("\(marks) mark\(marks == 1 ? "" : "s")")
    }
}

enum VerdictStyle {
    static func color(_ verdict: MPVerdict) -> Color {
        switch verdict {
        case .earned: return Ink.awarded
        case .notEarned: return Ink.notAwarded
        case .unclear, .selfAssessed: return Ink.unresolved
        case .notAttempted: return Ink.unresolved
        }
    }

    static func glyph(_ verdict: MPVerdict) -> String {
        switch verdict {
        case .earned: return "✓"
        case .notEarned: return "✗"
        case .unclear: return "?"
        case .selfAssessed: return "✓"
        case .notAttempted: return "–"
        }
    }

    /// Copy discipline: the app never says "wrong". It says what the scheme wanted.
    static func word(_ verdict: MPVerdict) -> String {
        switch verdict {
        case .earned: return "Awarded"
        case .notEarned: return "Not awarded"
        case .unclear: return "You decide"
        case .selfAssessed: return "You ticked it"
        case .notAttempted: return "Blank"
        }
    }

    /// Red is the pen on a refused mark, not a shading for "not perfect". A part
    /// still waiting on the student's own tick has not been refused either, and
    /// colouring it as one is the fastest way to teach them to stop trusting
    /// the colour. So: green full, grey undecided, red blank-and-refused, graphite
    /// for everything in between.
    static func tallyColor(earned: Int, available: Int, provisional: Bool) -> Color {
        if provisional { return Ink.unresolved }
        if earned == available { return Ink.awarded }
        if earned == 0 { return Ink.notAwarded }
        return Ink.graphite
    }
}

/// The teacher's mark in the margin: a glyph drawn thin, never a filled tile.
struct VerdictMark: View {
    let verdict: MPVerdict
    var size: CGFloat = 20

    var body: some View {
        Text(VerdictStyle.glyph(verdict))
            .font(.system(size: size, weight: .medium, design: .serif))
            .foregroundStyle(VerdictStyle.color(verdict))
            .frame(width: size + 6, alignment: .center)
            .accessibilityLabel(VerdictStyle.word(verdict))
    }
}

/// `3/7` with the two halves aligned on the same baseline, digits tabular so a
/// column of them reads like a marks table.
struct Tally: View {
    let earned: Int
    let available: Int
    var provisional: Bool = false
    var font: Font = PaperType.tally

    var body: some View {
        (Text("\(earned)")
            .foregroundStyle(VerdictStyle.tallyColor(earned: earned, available: available,
                                                     provisional: provisional))
         + Text("/\(available)")
            .foregroundStyle(Ink.pencil))
            .font(font)
            .monospacedDigit()
    }
}

/// The one button shape in the app: squared, ink-blue text on paper, hairline
/// when secondary.
struct InkButtonStyle: ButtonStyle {
    enum Emphasis { case primary, quiet, verdict

        var foreground: Color {
            switch self {
            case .primary, .quiet: return Ink.inkBlue
            case .verdict: return Ink.notAwarded
            }
        }
    }

    var emphasis: Emphasis = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PaperType.action)
            .foregroundStyle(emphasis.foreground)
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(emphasis == .primary ? Ink.inkBlue.opacity(configuration.isPressed ? 0.16 : 0.10)
                                                        : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Ink.hairline, lineWidth: emphasis == .primary ? 0 : 0.5)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

extension View {
    /// The desk: paper behind, hairline tab bar, no translucency over the page.
    func examDesk() -> some View {
        scrollContentBackground(.hidden)
            .background(PaperBackground())
            .tint(Ink.inkBlue)
    }
}

private struct HideListChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Ink.paper)
            // The desk is paper all the way down; a translucent bar floating over
            // the page is the one thing that would make this look like a stock app.
            .toolbarBackground(Ink.paper, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
    }
}

extension View {
    func onPaper() -> some View { modifier(HideListChrome()) }
}

extension View {
    /// Hiding the table's chrome is not enough: iOS still paints each row with
    /// `systemBackground`, which is pure black in dark mode and shows at the sides
    /// of any row that insets its own card. Clear lets the paper behind show.
    func paperRow() -> some View { listRowBackground(Color.clear) }
}

private struct WidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

extension View {
    /// The layout breakpoint is a physical width, not a size class — an iPhone in
    /// landscape is still too narrow to put the working beside the answer.
    func readWidth(_ onChange: @escaping (CGFloat) -> Void) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: WidthKey.self, value: proxy.size.width)
        })
        .onPreferenceChange(WidthKey.self, perform: onChange)
    }
}
