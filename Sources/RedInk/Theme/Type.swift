import SwiftUI
import UIKit

/// Type carries the personality here: the question is set like a printed paper,
/// the marks are set like a teacher's tally, and everything else stays quiet.
enum PaperType {
    /// The mark scheme's prose and the question stem. Serif, generous leading.
    static let stem = Font.system(size: 17, weight: .regular, design: .serif)
    static let stemSecondary = Font.system(size: 15.5, weight: .regular, design: .serif)

    /// The tally on the mark sheet — the biggest thing on any screen.
    static let tally = Font.system(size: 54, weight: .medium, design: .serif)
    static let tallySmall = Font.system(size: 30, weight: .medium, design: .serif)

    /// Codes, marks, timings: anything that has to line up in a column.
    static let figures = Font.system(size: 15, weight: .medium, design: .default).monospacedDigit()
    static let figuresLarge = Font.system(size: 20, weight: .semibold, design: .default).monospacedDigit()

    /// Marginalia — eyebrows, column heads, the printed labels of a mark scheme.
    /// Set with `.tracking(MarginalTracking)` wherever it appears, since tracking
    /// is a text attribute rather than a font one.
    static let marginal = Font.system(size: 11, weight: .semibold, design: .default)
    static let marginalTracking: CGFloat = 0.9

    /// UI chrome: buttons, tab labels, the running commentary.
    static let body = Font.system(size: 15, weight: .regular)
    static let action = Font.system(size: 16, weight: .semibold)

    /// The student's own words, quoted back to them.
    static let quote = Font.system(size: 15, weight: .regular, design: .serif).italic()

    /// The answer box's prompt. Italic is used for two things only — a quote and an
    /// invitation to write — and never for chrome.
    static let prompt = Font.system(size: 15.5, weight: .regular, design: .serif).italic()
}

/// The same decision as the serif above, for the UIKit surface that holds the
/// Pencil. An answer set in the same face as the question stem reads as one
/// document; a different serif reads as a paste-in.
enum DeskFont {
    static let answer: UIFont = {
        let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
        return UIFont(descriptor: base.withDesign(.serif) ?? base, size: 16.5)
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
