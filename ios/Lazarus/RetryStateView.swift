// The Retry_State shown when a request fails or a photo cannot be prepared.
// Requirements 4.5, 4.6, 10.1–10.10.
import UIKit
import LazarusKit

/// Shows the fixed one-sentence message from `FailurePresentation` (never the server
/// `error.message`, 10.10) and only the controls that presentation offers:
/// - Retry for network, server, and rate-limit failures (10.1–10.4). On rate limit it stays
///   disabled for `retryDisabledSeconds` (10.4).
/// - Choose Again for 413 and image-preparation failures (4.5, 4.6, 10.7).
/// - Neither for quota, global cap, invite-code, and generic messages (10.5, 10.6, 10.8, 10.9).
///
/// The owner sets `onRetry` (resend the same Upload_JPEG, 10.3) and `onChooseAgain`, and calls
/// `configure(with:)` with the next failure. Retry disables itself on tap to prevent a double
/// submit; the next `configure(with:)` resets it.
final class RetryStateView: UIView {

    /// Called when the user taps Retry. The button is already disabled when this runs.
    var onRetry: (() -> Void)?
    /// Called when the user taps Choose Again.
    var onChooseAgain: (() -> Void)?

    private(set) var presentation: FailurePresentation

    private let stackView = UIStackView()
    private let messageLabel = UIFactory.makeLabel(style: .body, color: Palette.textPrimary)
    private let retryButton = UIFactory.makeButton(title: Copy.retry, style: .primary)
    private let chooseAgainButton = UIFactory.makeButton(title: Copy.chooseAgain, style: .primary)

    /// Monotonic time (`ProcessInfo.systemUptime`) at which a rate-limited Retry becomes enabled.
    /// Kept separately from the timer so the wait survives the view leaving and rejoining a window.
    private var retryEnableUptime: TimeInterval?
    private var retryTimer: Timer?
    /// Set by `configure(with:)`; the message is announced the next time the view is on screen.
    private var needsAnnouncement = false

    init(presentation: FailurePresentation) {
        self.presentation = presentation
        super.init(frame: .zero)
        setUpViews()
        configure(with: presentation)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        retryTimer?.invalidate()
    }

    // MARK: - Configuration

    /// Replaces the message and controls. Cancels any pending Retry wait from the previous failure.
    func configure(with presentation: FailurePresentation) {
        self.presentation = presentation
        stopRetryTimer()

        messageLabel.text = presentation.message

        retryButton.isHidden = !presentation.offersRetry
        if presentation.offersRetry, let seconds = presentation.retryDisabledSeconds, seconds > 0 {
            retryEnableUptime = ProcessInfo.processInfo.systemUptime + TimeInterval(seconds)
            retryButton.isEnabled = false
        } else {
            retryEnableUptime = nil
            retryButton.isEnabled = presentation.offersRetry
        }

        chooseAgainButton.isHidden = !presentation.offersChooseAgain
        chooseAgainButton.isEnabled = presentation.offersChooseAgain
        // Choose Again is the main action when Retry is not offered.
        chooseAgainButton.style = presentation.offersRetry ? .secondary : .primary

        needsAnnouncement = true
        if window != nil {
            startRetryTimerIfNeeded()
            announceIfNeeded()
        }
    }

    // MARK: - Window lifecycle

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            stopRetryTimer()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            startRetryTimerIfNeeded()
            announceIfNeeded()
        }
    }

    override func removeFromSuperview() {
        stopRetryTimer()
        super.removeFromSuperview()
    }

    // MARK: - Retry timer (10.4)

    private func startRetryTimerIfNeeded() {
        stopRetryTimer()
        guard let enableUptime = retryEnableUptime else {
            return
        }
        let remaining = enableUptime - ProcessInfo.processInfo.systemUptime
        if remaining <= 0 {
            enableRetryAfterWait()
            return
        }
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            self?.enableRetryAfterWait()
        }
        // `.common` keeps the timer firing while a parent scroll view is tracking a touch.
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }

    private func stopRetryTimer() {
        retryTimer?.invalidate()
        retryTimer = nil
    }

    private func enableRetryAfterWait() {
        stopRetryTimer()
        retryEnableUptime = nil
        guard presentation.offersRetry else {
            return
        }
        retryButton.isEnabled = true
    }

    // MARK: - Actions

    @objc private func retryTapped() {
        guard retryButton.isEnabled else {
            return
        }
        // Prevents a double submit; the owner reconfigures on the next outcome.
        retryButton.isEnabled = false
        onRetry?()
    }

    @objc private func chooseAgainTapped() {
        onChooseAgain?()
    }

    // MARK: - Accessibility

    /// Moves VoiceOver focus to the message so it is read when the Retry_State appears.
    private func announceIfNeeded() {
        guard needsAnnouncement else {
            return
        }
        needsAnnouncement = false
        UIAccessibility.post(notification: .layoutChanged, argument: messageLabel)
    }

    // MARK: - Layout

    private func setUpViews() {
        backgroundColor = Palette.background

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fill
        stackView.spacing = 16
        addSubview(stackView)

        stackView.addArrangedSubview(messageLabel)
        stackView.addArrangedSubview(retryButton)
        stackView.addArrangedSubview(chooseAgainButton)

        messageLabel.accessibilityTraits = .staticText

        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)
        chooseAgainButton.addTarget(self, action: #selector(chooseAgainTapped), for: .touchUpInside)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}
