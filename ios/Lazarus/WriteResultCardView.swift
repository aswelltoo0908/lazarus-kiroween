// The Write_Result_Card: a validated Write_Response or the Write_Unknown_Result.
// Voice-assistant Requirements 12.1-12.7, 18.1, 18.2.
import UIKit
import LazarusKit

/// Shows a Write_Response as paragraphs with Copy and a tap-only Read Aloud / Stop Reading control,
/// or the Write_Unknown_Result with Retry and no Copy.
///
/// Nothing is read aloud until the user taps Read Aloud (12.4). The host calls `stopReading()`
/// from `stopActivity()` (tab change, screen leaving). Text is never logged.
final class WriteResultCardView: UIView {

    /// Called when the user taps Retry in the unknown state (12.7).
    var onRetry: (() -> Void)?

    /// `true` while the speech reader is reading this card's result.
    var isReading: Bool {
        return speechReader.isSpeaking
    }

    private let speechReader: SpeechReader
    private let stackView = UIStackView()
    private let paragraphStack = UIStackView()
    private let testDataLabel = UIFactory.makeLabel(text: Copy.testDataLabel, style: .subheadline,
                                                    color: Palette.textSecondary)
    private let copiedLabel = UIFactory.makeLabel(text: Copy.copied, style: .subheadline,
                                                  color: Palette.textPrimary)
    private let copyButton = UIFactory.makeButton(title: Copy.copy, style: .primary)
    private let readButton = UIFactory.makeButton(title: Copy.readAloud, style: .secondary)
    private let unknownLabel = UIFactory.makeLabel(text: Copy.writeUnknownMessage, style: .body)
    private let retryButton = UIFactory.makeButton(title: Copy.retry, style: .primary)

    private var result = ""
    private var paragraphs: [String] = []
    private var readerLanguage: String?

    /// `reader` is injectable for the host or tests; by default the card owns one.
    init(speechReader: SpeechReader = SpeechReader()) {
        self.speechReader = speechReader
        super.init(frame: .zero)
        setUpViews()
        self.speechReader.onStateChange = { [weak self] speaking in
            self?.updateReadButton(speaking: speaking)
        }
        showUnknown()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Public API

    /// Shows a validated response. `readerLanguage` is the Target_Language tag only for Translate to
    /// a non-English Target_Language; otherwise nil, which reads with an en-US voice (12.6).
    /// Stops any reading of the previous result and resets "Copied".
    func show(response: WriteResponse, readerLanguage: String?) {
        speechReader.stop()
        result = response.result
        self.readerLanguage = readerLanguage
        paragraphs = response.result
            .components(separatedBy: "\n\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        for view in paragraphStack.arrangedSubviews {
            paragraphStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for paragraph in paragraphs {
            let label = UIFactory.makeLabel(text: paragraph, style: .body)
            label.accessibilityTraits = .staticText
            paragraphStack.addArrangedSubview(label)
        }

        paragraphStack.isHidden = false
        testDataLabel.isHidden = response.source != .fixture
        copiedLabel.isHidden = true
        copyButton.isHidden = false
        readButton.isHidden = false
        unknownLabel.isHidden = true
        retryButton.isHidden = true
        retryButton.isEnabled = true
        updateReadButton(speaking: false)
    }

    /// Shows the Write_Unknown_Result with Retry and no Copy (12.7).
    func showUnknown() {
        speechReader.stop()
        result = ""
        paragraphs = []
        readerLanguage = nil
        for view in paragraphStack.arrangedSubviews {
            paragraphStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        paragraphStack.isHidden = true
        testDataLabel.isHidden = true
        copiedLabel.isHidden = true
        copyButton.isHidden = true
        readButton.isHidden = true
        unknownLabel.isHidden = false
        retryButton.isHidden = false
        retryButton.isEnabled = true
        UIAccessibility.post(notification: .layoutChanged, argument: unknownLabel)
    }

    /// Stops reading immediately and resets the control. Safe to call at any time.
    func stopReading() {
        speechReader.stop()
        updateReadButton(speaking: false)
    }

    // MARK: - Actions

    @objc private func copyTapped() {
        UIPasteboard.general.string = result
        copiedLabel.isHidden = false
        UIAccessibility.post(notification: .announcement, argument: Copy.copied)
    }

    @objc private func readTapped() {
        if speechReader.isSpeaking {
            speechReader.stop()
            updateReadButton(speaking: false)
            return
        }
        guard !paragraphs.isEmpty else {
            return
        }
        if let language = readerLanguage {
            speechReader.speak(paragraphs, language: language)
        } else {
            speechReader.speak(paragraphs)
        }
    }

    @objc private func retryTapped() {
        guard retryButton.isEnabled else {
            return
        }
        retryButton.isEnabled = false
        onRetry?()
    }

    private func updateReadButton(speaking: Bool) {
        let title = speaking ? Copy.stopReading : Copy.readAloud
        readButton.setTitle(title, for: .normal)
        readButton.accessibilityLabel = title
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

        paragraphStack.axis = .vertical
        paragraphStack.alignment = .fill
        paragraphStack.distribution = .fill
        paragraphStack.spacing = 12

        testDataLabel.accessibilityLabel = Copy.testDataLabel
        copiedLabel.accessibilityLabel = Copy.copied
        copyButton.accessibilityLabel = Copy.copy
        retryButton.accessibilityLabel = Copy.retry

        stackView.addArrangedSubview(testDataLabel)
        stackView.addArrangedSubview(paragraphStack)
        stackView.addArrangedSubview(copyButton)
        stackView.addArrangedSubview(copiedLabel)
        stackView.addArrangedSubview(readButton)
        stackView.addArrangedSubview(unknownLabel)
        stackView.addArrangedSubview(retryButton)

        copyButton.addTarget(self, action: #selector(copyTapped), for: .touchUpInside)
        readButton.addTarget(self, action: #selector(readTapped), for: .touchUpInside)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}
