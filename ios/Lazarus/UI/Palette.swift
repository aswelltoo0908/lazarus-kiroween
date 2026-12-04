import UIKit

/// Explicit sRGB colors for the whole app (Warm-White & Lazarus-Amber aesthetic).
///
/// iOS 12 has no dynamic system colors, so every color is fixed. Dynamic system
/// colors (`systemBackground`, `label`, `secondaryLabel`, `systemRed`, ...) are
/// never used. Risk levels always pair a color with a text label; color is never
/// the only signal. Every text/background pair meets WCAG AA (>= 4.5:1).
enum Palette {
    // MARK: Surfaces and text

    static let background = Palette.rgb(0xFAF7F0)
    static let cardSurface = Palette.rgb(0xFFFFFF)
    static let warmCanvas = Palette.rgb(0xFAF7F0)
    static let amberAccent = Palette.rgb(0xF28500)
    static let amberSoftFill = Palette.rgb(0xFFF3E0)
    static let amberBorder = Palette.rgb(0xE6D5B8)
    static let subtleBorder = Palette.rgb(0xE4DDD0)

    static let textPrimary = Palette.rgb(0x141417)
    static let textSecondary = Palette.rgb(0x4A4A50)
    static let errorText = Palette.rgb(0xB00020)
    static let fieldBorder = Palette.rgb(0x7A7067)

    // MARK: Primary (filled) warm-amber button (contrast >= 4.6:1 with #FFFFFF)

    static let primaryButtonBackground = Palette.rgb(0xC85000)
    static let primaryButtonHighlightedBackground = Palette.rgb(0x9A3B00)
    static let primaryButtonText = Palette.rgb(0xFFFFFF)
    static let primaryButtonDisabledBackground = Palette.rgb(0xDED8CE)
    static let primaryButtonDisabledText = Palette.rgb(0x4A4A50)

    // MARK: Secondary (outlined) warm-amber button

    static let secondaryButtonBackground = Palette.rgb(0xFFFFFF)
    static let secondaryButtonHighlightedBackground = Palette.rgb(0xFFF3E0)
    static let secondaryButtonText = Palette.rgb(0xB84700)
    static let secondaryButtonBorder = Palette.rgb(0xB84700)
    static let secondaryButtonDisabledText = Palette.rgb(0x6B6B6B)
    static let secondaryButtonDisabledBorder = Palette.rgb(0x6B6B6B)

    // MARK: Risk levels (always shown with a text label)

    static let riskHigh = RiskColors(background: Palette.rgb(0xFDE2E1), text: Palette.rgb(0x8A1C14))
    static let riskMedium = RiskColors(background: Palette.rgb(0xFFF1C7), text: Palette.rgb(0x6B4A00))
    static let riskLow = RiskColors(background: Palette.rgb(0xDFF1E3), text: Palette.rgb(0x1E5A2B))
    static let riskUnknown = RiskColors(background: Palette.rgb(0xE6E8EB), text: Palette.rgb(0x2E3338))

    // MARK: "Test data" badge for fixture results and Fixture_Mode

    static let testDataBackground = Palette.rgb(0x5B2A86)
    static let testDataText = Palette.rgb(0xFFFFFF)

    /// Builds an opaque sRGB color from `0xRRGGBB`.
    static func rgb(_ hex: UInt32) -> UIColor {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        return UIColor(red: red, green: green, blue: blue, alpha: 1.0)
    }
}

struct RiskColors {
    let background: UIColor
    let text: UIColor
}
