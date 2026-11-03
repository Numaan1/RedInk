import SwiftUI

/// The palette. Named for the desk the app is modelled on: paper, the ink you
/// write in, and the pen the marker uses. Colour is reserved for verdicts, so
/// nothing else on screen is saturated.
enum Ink {
    // Ground
    static let paper = Color(light: 0xF9F6EF, dark: 0x1B1A19)
    static let paperRaised = Color(light: 0xFDFBF6, dark: 0x232220)

    // Writing
    static let graphite = Color(light: 0x1A1C1E, dark: 0xEDEAE3)
    static let pencil = Color(light: 0x6B6862, dark: 0x9C978D)
    static let hairline = Color(light: 0xDAD5C9, dark: 0x3A3833)

    // The one accent
    static let inkBlue = Color(light: 0x1F3A93, dark: 0x8FA5DC)

    // Verdicts only
    static let awarded = Color(light: 0x2F6B4F, dark: 0x6FBB96)
    static let notAwarded = Color(light: 0xB3392F, dark: 0xE0776B)
    static let unresolved = Color(light: 0x8A867C, dark: 0x7E7A70)

    /// The vertical rule a teacher draws down the margin of a marked script.
    static let marginRule = Color(light: 0xC9BFA8, dark: 0x4A473F)
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor(light: light, dark: dark))
    }
}

private extension UIColor {
    convenience init(light: UInt32, dark: UInt32) {
        self.init { style in
            style.userInterfaceStyle == .dark
                ? UIColor(hex: dark) ?? .label
                : UIColor(hex: light) ?? .label
        }
    }

    convenience init?(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1
        )
    }
}
