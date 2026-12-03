import UIKit

/// A vertical stack inside a vertical-only scroll view.
///
/// Pin this view to all four edges of a view controller's `view` (see
/// `install(in:)`). The stack fills the scroll view's width minus the side
/// margins, which include the horizontal safe area. The scroll view's automatic
/// content inset adjustment covers the top and bottom safe area (navigation bar,
/// home indicator). Content taller than the screen scrolls, so every element is
/// reachable at the largest accessibility text sizes (Requirement 14.2).
final class ScrollingStackView: UIView {
    let scrollView = UIScrollView()
    let stackView = UIStackView()

    /// Space between the scroll view's top/bottom edges and the stack.
    private let verticalMargin: CGFloat

    init(spacing: CGFloat = 16, horizontalMargin: CGFloat = 16, verticalMargin: CGFloat = 20) {
        self.verticalMargin = verticalMargin
        super.init(frame: .zero)
        setUp(spacing: spacing, horizontalMargin: horizontalMargin)
    }

    required init?(coder aDecoder: NSCoder) {
        self.verticalMargin = 20
        super.init(coder: aDecoder)
        setUp(spacing: 16, horizontalMargin: 16)
    }

    /// Adds this view to `viewController.view`, pinned to all four edges, and
    /// sets the page background color.
    func install(in viewController: UIViewController) {
        let host: UIView = viewController.view
        host.backgroundColor = Palette.background
        translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: host.topAnchor),
            bottomAnchor.constraint(equalTo: host.bottomAnchor),
            leadingAnchor.constraint(equalTo: host.leadingAnchor),
            trailingAnchor.constraint(equalTo: host.trailingAnchor)
        ])
    }

    /// Appends `view` to the bottom of the stack.
    func addArranged(_ view: UIView) {
        stackView.addArrangedSubview(view)
    }

    /// Appends fixed empty space of `height` points, in addition to the stack spacing.
    func addSpacer(_ height: CGFloat) {
        let spacer = UIView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.isAccessibilityElement = false
        spacer.backgroundColor = .clear
        let constraint = spacer.heightAnchor.constraint(equalToConstant: height)
        constraint.isActive = true
        stackView.addArrangedSubview(spacer)
    }

    private func setUp(spacing: CGFloat, horizontalMargin: CGFloat) {
        backgroundColor = Palette.background
        preservesSuperviewLayoutMargins = false
        insetsLayoutMarginsFromSafeArea = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: horizontalMargin,
                                                           bottom: 0, trailing: horizontalMargin)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = Palette.background
        scrollView.alwaysBounceVertical = true
        scrollView.alwaysBounceHorizontal = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.keyboardDismissMode = .interactive
        scrollView.contentInsetAdjustmentBehavior = .automatic
        addSubview(scrollView)

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fill
        stackView.spacing = spacing
        scrollView.addSubview(stackView)

        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),

            // Content is exactly as wide as the visible frame: no horizontal scrolling.
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),

            // Horizontal: side margins, including the horizontal safe area.
            stackView.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),

            // Vertical: the stack defines the scrollable content height.
            stackView.topAnchor.constraint(equalTo: content.topAnchor, constant: verticalMargin),
            stackView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -verticalMargin)
        ])
    }
}
