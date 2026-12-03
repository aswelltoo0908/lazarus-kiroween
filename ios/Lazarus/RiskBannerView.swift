import UIKit
import LazarusKit

/// The risk banner shown above a result's title when `risk` is non-null (Requirement 9).
///
/// Layout, top to bottom, in a vertical stack inside a rounded, tinted box:
/// 1. the text label for the level ("High risk", "Medium risk", "Low risk", "Unknown"),
///    always present, so the level never depends on color alone (9.1, 9.2);
/// 2. `risk.advice` exactly as received from the server (9.3);
/// 3. the extra line from `ResultPresentation.riskExtraLine(for:)`, when there is one:
///    the 7726 / ReportFraud.ftc.gov line for high risk (9.4) or
///    "Low risk is not a guarantee." for low risk (9.5).
///
/// Every label uses Dynamic Type and wraps (Requirement 14.1, 14.2).
///
/// VoiceOver reads the banner as one element whose label joins the visible texts in
/// display order, so the level, the advice, and the official next step are heard together.
final class RiskBannerView: UIView {
    private let stackView = UIStackView()
    private let levelLabel = UIFactory.makeLabel(style: .headline)
    private let adviceLabel = UIFactory.makeLabel(style: .body)
    private let extraLabel = UIFactory.makeLabel(style: .body)

    init(risk: Risk) {
        super.init(frame: .zero)
        setUp()
        configure(with: risk)
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        setUp()
    }

    /// Shows `risk`. Safe to call again to replace the banner's content.
    func configure(with risk: Risk) {
        let colors = RiskBannerView.colors(for: risk.level)
        backgroundColor = colors.background
        layer.borderColor = colors.text.cgColor

        let labelText = ResultPresentation.riskLabel(risk.level)
        levelLabel.text = labelText
        levelLabel.textColor = colors.text

        adviceLabel.text = risk.advice
        adviceLabel.textColor = colors.text
        adviceLabel.isHidden = risk.advice.isEmpty

        let extraText = ResultPresentation.riskExtraLine(for: risk)
        extraLabel.text = extraText
        extraLabel.textColor = colors.text
        extraLabel.isHidden = extraText == nil

        accessibilityLabel = RiskBannerView.joinedForSpeech([labelText, risk.advice, extraText ?? ""])
    }

    // MARK: - Private

    private func setUp() {
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 12.0
        layer.borderWidth = 1.0
        clipsToBounds = true
        preservesSuperviewLayoutMargins = false
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fill
        stackView.spacing = 8
        stackView.addArrangedSubview(levelLabel)
        stackView.addArrangedSubview(adviceLabel)
        stackView.addArrangedSubview(extraLabel)
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor)
        ])

        // One VoiceOver element for the whole banner; the child labels are not read separately.
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    /// The Palette colors for each level. The text color also draws the border.
    private static func colors(for level: RiskLevel) -> RiskColors {
        switch level {
        case .high: return Palette.riskHigh
        case .medium: return Palette.riskMedium
        case .low: return Palette.riskLow
        case .unknown: return Palette.riskUnknown
        }
    }

    /// Joins non-empty parts with ". ", or with " " when a part already ends in
    /// sentence punctuation, so VoiceOver never reads doubled punctuation.
    private static func joinedForSpeech(_ parts: [String]) -> String {
        var result = ""
        for raw in parts {
            let part = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if part.isEmpty {
                continue
            }
            if !result.isEmpty {
                let endsSentence = result.hasSuffix(".") || result.hasSuffix("!") || result.hasSuffix("?")
                result += endsSentence ? " " : ". "
            }
            result += part
        }
        return result
    }
}
