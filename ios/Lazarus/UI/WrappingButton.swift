import UIKit

/// Visual style for `WrappingButton`.
enum ButtonStyle {
    /// Filled background, white title. Use for the main action on a screen.
    case primary
    /// White background, colored title and border.
    case secondary
}

/// A `UIButton` whose height grows with a multi-line Dynamic Type title.
///
/// `UIButton` sizes itself from a single-line title, so at accessibility text
/// sizes a wrapped title would be clipped. This subclass reports an intrinsic
/// size from its `titleLabel` measured at the button's current width, and keeps
/// at least a 44 pt touch target. Create it with `WrappingButton(type: .system)`
/// or through `UIFactory.makeButton(title:style:)`.
final class WrappingButton: UIButton {
    static let minimumHeight: CGFloat = 44.0

    var style: ButtonStyle = .primary {
        didSet { applyStyle() }
    }

    override var isEnabled: Bool {
        didSet { updateBorderColor() }
    }

    override var intrinsicContentSize: CGSize {
        guard let label = titleLabel else {
            return super.intrinsicContentSize
        }
        let horizontalInsets = contentEdgeInsets.left + contentEdgeInsets.right
            + titleEdgeInsets.left + titleEdgeInsets.right
        let verticalInsets = contentEdgeInsets.top + contentEdgeInsets.bottom
            + titleEdgeInsets.top + titleEdgeInsets.bottom
        let maxWidth = label.preferredMaxLayoutWidth > 0
            ? label.preferredMaxLayoutWidth
            : CGFloat.greatestFiniteMagnitude
        let labelSize = label.sizeThatFits(CGSize(width: maxWidth, height: CGFloat.greatestFiniteMagnitude))
        let width = ceil(labelSize.width + horizontalInsets)
        let height = max(ceil(labelSize.height + verticalInsets), WrappingButton.minimumHeight)
        return CGSize(width: width, height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let label = titleLabel else {
            return
        }
        let available = bounds.width
            - contentEdgeInsets.left - contentEdgeInsets.right
            - titleEdgeInsets.left - titleEdgeInsets.right
        if available > 0 && label.preferredMaxLayoutWidth != available {
            label.preferredMaxLayoutWidth = available
            invalidateIntrinsicContentSize()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    /// Applies colors, corner radius, and border for the current `style`.
    func applyStyle() {
        layer.cornerRadius = 8.0
        clipsToBounds = true
        switch style {
        case .primary:
            setTitleColor(Palette.primaryButtonText, for: .normal)
            setTitleColor(Palette.primaryButtonText, for: .highlighted)
            setTitleColor(Palette.primaryButtonDisabledText, for: .disabled)
            setBackgroundImage(WrappingButton.image(of: Palette.primaryButtonBackground), for: .normal)
            setBackgroundImage(WrappingButton.image(of: Palette.primaryButtonHighlightedBackground), for: .highlighted)
            setBackgroundImage(WrappingButton.image(of: Palette.primaryButtonDisabledBackground), for: .disabled)
            layer.borderWidth = 0
        case .secondary:
            setTitleColor(Palette.secondaryButtonText, for: .normal)
            setTitleColor(Palette.secondaryButtonText, for: .highlighted)
            setTitleColor(Palette.secondaryButtonDisabledText, for: .disabled)
            setBackgroundImage(WrappingButton.image(of: Palette.secondaryButtonBackground), for: .normal)
            setBackgroundImage(WrappingButton.image(of: Palette.secondaryButtonHighlightedBackground), for: .highlighted)
            setBackgroundImage(WrappingButton.image(of: Palette.secondaryButtonBackground), for: .disabled)
            layer.borderWidth = 2.0
        }
        updateBorderColor()
    }

    private func updateBorderColor() {
        switch style {
        case .primary:
            layer.borderColor = nil
        case .secondary:
            let color = isEnabled ? Palette.secondaryButtonBorder : Palette.secondaryButtonDisabledBorder
            layer.borderColor = color.cgColor
        }
    }

    /// A 1x1 image of `color`, stretched by `UIButton` to fill its background.
    private static func image(of color: UIColor) -> UIImage {
        let size = CGSize(width: 1, height: 1)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
