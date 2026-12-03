import UIKit

/// Explicit sRGB colors for the whole app.
///
/// iOS 12 has no dynamic system colors, so every color is fixed. Dynamic system
/// colors (`systemBackground`, `label`, `secondaryLabel`, `systemRed`, ...) are
/// never used. Risk levels always pair a color with a text label; color is never
/// the only signal.
///
/// WCAG 2.x contrast ratios (computed from the sRGB values below):
///
/// | Foreground                | Background                  | Ratio   |
/// |---------------------------|-----------------------------|---------|
/// | textPrimary    #1A1A1A    | background       #FFFFFF    | 17.40:1 |
/// | textSecondary  #4A4A4A    | background       #FFFFFF    |  8.86:1 |
/// | errorText      #B00020    | background       #FFFFFF    |  7.33:1 |
/// | fieldBorder    #6B6B6B    | background       #FFFFFF    |  5.33:1 |
/// | primaryButtonText #FFFFFF | primaryButton    #0B4F9C    |  8.04:1 |
/// | primaryButtonText #FFFFFF | primaryHighlight #083A73    | 11.27:1 |
/// | disabledText   #4A4A4A    | primaryDisabled  #D5D9DE    |  6.25:1 |
/// | secondaryText  #0B4F9C    | background       #FFFFFF    |  8.04:1 |
/// | secondaryText  #0B4F9C    | secondaryHighlight #E3ECF7  |  6.74:1 |
/// | secondaryDisabledText #6B6B6B | background   #FFFFFF    |  5.33:1 |
/// | riskHighText   #8A1C14    | riskHighBackground #FDE2E1  |  7.60:1 |
/// | riskMediumText #6B4A00    | riskMediumBackground #FFF1C7|  7.16:1 |
/// | riskLowText    #1E5A2B    | riskLowBackground #DFF1E3   |  6.98:1 |
/// | riskUnknownText #2E3338   | riskUnknownBackground #E6E8EB | 10.39:1 |
/// | testDataText   #FFFFFF    | testDataBackground #5B2A86  |  9.90:1 |
///
/// Every text pair meets WCAG AA (4.5:1). Borders meet the 3:1 non-text minimum.
enum Palette {
    // MARK: Surfaces and text

    static let background = Palette.rgb(0xFFFFFF)
    static let textPrimary = Palette.rgb(0x1A1A1A)
    static let textSecondary = Palette.rgb(0x4A4A4A)
    static let errorText = Palette.rgb(0xB00020)
    static let fieldBorder = Palette.rgb(0x6B6B6B)

    // MARK: Primary (filled) button

    static let primaryButtonBackground = Palette.rgb(0x0B4F9C)
    static let primaryButtonHighlightedBackground = Palette.rgb(0x083A73)
    static let primaryButtonText = Palette.rgb(0xFFFFFF)
    static let primaryButtonDisabledBackground = Palette.rgb(0xD5D9DE)
    static let primaryButtonDisabledText = Palette.rgb(0x4A4A4A)

    // MARK: Secondary (outlined) button

    static let secondaryButtonBackground = Palette.rgb(0xFFFFFF)
    static let secondaryButtonHighlightedBackground = Palette.rgb(0xE3ECF7)
    static let secondaryButtonText = Palette.rgb(0x0B4F9C)
    static let secondaryButtonBorder = Palette.rgb(0x0B4F9C)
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

/// Background and text colors for one risk level. The text color is also used
/// for the banner border, so the border meets the 3:1 non-text minimum against
/// the white page background.
struct RiskColors {
    let background: UIColor
    let text: UIColor
}
