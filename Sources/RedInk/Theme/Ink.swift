import SwiftUI
import UIKit

/// The palette, stated once as hex pairs and handed out in both flavours. The desk
/// it is named for: paper, the ink you write in, and the pen the marker uses.
/// Colour is reserved for verdicts, so nothing else on screen is saturated.
///
/// `InkUI` exists because PencilKit bakes a colour into every stroke and a text
/// view wants a UIKit colour — neither resolves a dynamic colour for you, so the
/// interface style is asked for out loud.
enum Hex {
    typealias Pair = (light: UInt32, dark: UInt32)

    // Ground
    static let paper: Pair = (light: 0xF9F6EF, dark: 0x1B1A19)
    static let paperRaised: Pair = (light: 0xFDFBF6, dark: 0x232220)

    // Writing
    static let graphite: Pair = (light: 0x1A1C1E, dark: 0xEDEAE3)
    static let pencil: Pair = (light: 0x6B6862, dark: 0x9C978D)
    static let hairline: Pair = (light: 0xDAD5C9, dark: 0x3A3833)

    // The one accent
    static let inkBlue: Pair = (light: 0x1F3A93, dark: 0x8FA5DC)

    // Verdicts only
    static let awarded: Pair = (light: 0x2F6B4F, dark: 0x6FBB96)
    static let notAwarded: Pair = (light: 0xB3392F, dark: 0xE0776B)

    /// "Still the student's to decide" is grey, but it is grey with words next to
    /// it at reading size, so it has to clear the same contrast bar as the ink.
    static let unresolved: Pair = (light: 0x6E6A60, dark: 0xA8A296)

    /// The vertical rule a teacher draws down the margin of a marked script.
    static let marginRule: Pair = (light: 0xC9BFA8, dark: 0x4A473F)
}

enum InkUI {
    static let paper = UIColor(palette: Hex.paper)
    static let paperRaised = UIColor(palette: Hex.paperRaised)

    static let graphite = UIColor(palette: Hex.graphite)
    static let pencil = UIColor(palette: Hex.pencil)
    static let hairline = UIColor(palette: Hex.hairline)

    static let inkBlue = UIColor(palette: Hex.inkBlue)

    static let awarded = UIColor(palette: Hex.awarded)
    static let notAwarded = UIColor(palette: Hex.notAwarded)
    static let unresolved = UIColor(palette: Hex.unresolved)

    static let marginRule = UIColor(palette: Hex.marginRule)

    /// The concrete colour this palette entry has in the given appearance.
    static func resolved(_ color: UIColor, for scheme: ColorScheme) -> UIColor {
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light))
    }
}

enum Ink {
    static let paper = Color(uiColor: InkUI.paper)
    static let paperRaised = Color(uiColor: InkUI.paperRaised)

    static let graphite = Color(uiColor: InkUI.graphite)
    static let pencil = Color(uiColor: InkUI.pencil)
    static let hairline = Color(uiColor: InkUI.hairline)

    static let inkBlue = Color(uiColor: InkUI.inkBlue)

    static let awarded = Color(uiColor: InkUI.awarded)
    static let notAwarded = Color(uiColor: InkUI.notAwarded)
    static let unresolved = Color(uiColor: InkUI.unresolved)

    static let marginRule = Color(uiColor: InkUI.marginRule)
}

extension UIColor {
    convenience init(palette: Hex.Pair) {
        self.init { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: palette.dark) : UIColor(hex: palette.light)
        }
    }

    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                  green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(hex & 0xFF) / 255.0,
                  alpha: 1)
    }
}
