import UIKit

/// A bordered `UITextField` with inner padding and a height that follows
/// Dynamic Type, never shorter than a 44 pt touch target.
final class InsetTextField: UITextField {
    static let minimumHeight: CGFloat = 44.0

    var textInsets = UIEdgeInsets(top: 10, left: 12, bottom: 10, right: 12) {
        didSet {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    override var intrinsicContentSize: CGSize {
        let base = super.intrinsicContentSize
        let lineHeight = ceil((font ?? UIFont.preferredFont(forTextStyle: .body)).lineHeight)
        let height = max(lineHeight + textInsets.top + textInsets.bottom, InsetTextField.minimumHeight)
        return CGSize(width: base.width + textInsets.left + textInsets.right, height: height)
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect {
        return super.textRect(forBounds: bounds.inset(by: textInsets))
    }

    override func editingRect(forBounds bounds: CGRect) -> CGRect {
        return super.editingRect(forBounds: bounds.inset(by: textInsets))
    }

    override func placeholderRect(forBounds bounds: CGRect) -> CGRect {
        return super.placeholderRect(forBounds: bounds.inset(by: textInsets))
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            invalidateIntrinsicContentSize()
        }
    }
}
