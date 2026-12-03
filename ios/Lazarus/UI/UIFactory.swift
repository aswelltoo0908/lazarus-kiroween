import UIKit

/// Factories for Dynamic Type text views.
///
/// Every view uses `UIFont.preferredFont(forTextStyle:)` with
/// `adjustsFontForContentSizeCategory = true`, so text follows the system text
/// size while the app is running. Labels and button titles wrap instead of
/// truncating (Requirement 14.1, 14.2). Place them in a `ScrollingStackView`
/// so every element stays reachable at the largest accessibility sizes.
enum UIFactory {
    /// A wrapping label. Vertical compression resistance is required, so Auto
    /// Layout grows the label's height instead of clipping lines.
    static func makeLabel(text: String? = nil,
                          style: UIFont.TextStyle = .body,
                          color: UIColor = Palette.textPrimary,
                          alignment: NSTextAlignment = .natural) -> UILabel {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = text
        label.font = UIFont.preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = false
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.textColor = color
        label.textAlignment = alignment
        label.backgroundColor = .clear
        label.setContentHuggingPriority(.defaultHigh, for: .vertical)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// A wrapping button, at least 44 pt tall, in the given style.
    static func makeButton(title: String,
                           style: ButtonStyle = .primary,
                           textStyle: UIFont.TextStyle = .headline) -> WrappingButton {
        let button = WrappingButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(title, for: .normal)
        button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        button.contentHorizontalAlignment = .center
        if let titleLabel = button.titleLabel {
            titleLabel.font = UIFont.preferredFont(forTextStyle: textStyle)
            titleLabel.adjustsFontForContentSizeCategory = true
            titleLabel.numberOfLines = 0
            titleLabel.lineBreakMode = .byWordWrapping
            titleLabel.textAlignment = .center
        }
        button.style = style
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: WrappingButton.minimumHeight).isActive = true
        button.setContentHuggingPriority(.defaultHigh, for: .vertical)
        button.setContentCompressionResistancePriority(.required, for: .vertical)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    /// A bordered single-line text field using the `.body` text style.
    static func makeTextField(placeholder: String? = nil) -> InsetTextField {
        let field = InsetTextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.adjustsFontSizeToFitWidth = false
        field.textColor = Palette.textPrimary
        field.tintColor = Palette.primaryButtonBackground
        field.backgroundColor = Palette.background
        field.borderStyle = .none
        field.layer.borderWidth = 1.0
        field.layer.borderColor = Palette.fieldBorder.cgColor
        field.layer.cornerRadius = 8.0
        field.clearButtonMode = .whileEditing
        if let placeholder = placeholder {
            // No font attribute, so the placeholder uses the field's Dynamic Type font.
            field.attributedPlaceholder = NSAttributedString(
                string: placeholder,
                attributes: [NSAttributedString.Key.foregroundColor: Palette.textSecondary])
            field.accessibilityLabel = placeholder
        }
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: InsetTextField.minimumHeight).isActive = true
        field.setContentHuggingPriority(.defaultHigh, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        return field
    }
}
