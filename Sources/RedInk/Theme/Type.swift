import SwiftUI
import UIKit

/// Type carries the personality here: the question is set like a printed paper,
/// the marks are set like a teacher's tally, and everything else stays quiet.
///
/// The reading sizes are text styles, not points, because the mark scheme prose is
/// what a student actually reads — and if their iPhone sets body text larger, the
/// scheme should get larger with it. The numbers stay fixed: a tally that changes
/// size with the type breaks the column it lives in.
enum PaperType {
    /// The mark scheme's prose and the question stem. Serif, generous leading.
    static let stem = Font.system(.body, design: .serif)
    static let stemSecondary = Font.system(.subheadline, design: .serif)

    /// The tally on the mark sheet — the biggest thing on any screen.
    static let tally = Font.system(size: 54, weight: .medium, design: .serif)
    static let tallySmall = Font.system(size: 30, weight: .medium, design: .serif)

    /// Codes, marks, timings: anything that has to line up in a column.
    static let figures = Font.system(.subheadline, weight: .medium).monospacedDigit()
    static let figuresLarge = Font.system(size: 20, weight: .semibold, design: .default).monospacedDigit()

    /// Marginalia — eyebrows, column heads, the printed labels of a mark scheme.
    /// Set with `.tracking(PaperType.marginalTracking)` wherever it appears, since
    /// tracking is a text attribute rather than a font one.
    static let marginal = Font.system(.caption2, weight: .semibold)
    static let marginalTracking: CGFloat = 0.9

    /// UI chrome: buttons, tab labels, the running commentary.
    static let body = Font.system(.subheadline)
    static let action = Font.system(.callout, weight: .semibold)

    /// The student's own words, quoted back to them.
    static let quote = Font.system(.subheadline, design: .serif).italic()

    /// The answer box's prompt. Italic is used for two things only — a quote and an
    /// invitation to write — and never for chrome.
    static let prompt = Font.system(.subheadline, design: .serif).italic()
}

/// The same decision as the serif above, for the UIKit surface that holds the
/// Pencil. An answer set in the same face and the same text style as the question
/// stem reads as one document; a different serif reads as a paste-in. Going through
/// `preferredFont(forTextStyle:)` rather than a point size is what lets the box
/// follow the student's own reading size.
enum DeskFont {
    static let answer: UIFont = {
        let body = UIFont.preferredFont(forTextStyle: .body)
        guard let serif = body.fontDescriptor.withDesign(.serif) else { return body }
        return UIFont(descriptor: serif, size: 0)
    }()
}

enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 14
    static let l: CGFloat = 20
    static let xl: CGFloat = 28
    static let page: CGFloat = 20

    /// The annotated column on the right of every marking point row.
    static let verdictColumn: CGFloat = 58
}
