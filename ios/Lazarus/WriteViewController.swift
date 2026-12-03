// The Write tab: paste or type text, choose an operation, tap Send, read the result card.
// voice-assistant Requirements 1.5–1.7, 9.1, 9.4–9.6, 10.1–10.8, 17.3, 18.1, 18.2.
import UIKit
import LazarusKit

/// Write_Screen. Nothing is sent until the user taps Send, and nothing is read aloud until the user
/// taps Read Aloud on the result card.
///
/// The input, the selections, and the last result live in this instance, so they survive tab
/// switches (1.7). `stopActivity()` stops the card's reading (1.6, 18.2).
final class WriteViewController: UIViewController, UITextViewDelegate, TabActivityStopping {

    private let dependencies: AppDependencies
    private let writeService: WriteService
    private let speechReader: SpeechReader

    private var operation = WriteOperation.defaultOperation
    private var tone = Tone.defaultTone
    private var language = TargetLanguage.defaultLanguage
    private var isRequestInFlight = false

    /// The operation and target of the request that is producing (or produced) the result, so a
    /// Retry or a later selection change does not alter how the result is read aloud.
    private var requestOperation = WriteOperation.defaultOperation
    private var requestLanguage = TargetLanguage.defaultLanguage

    // MARK: Views

    private let content = ScrollingStackView()
    private let titleLabel = UIFactory.makeLabel(text: Copy.tabWrite, style: .title1, color: Palette.textPrimary)
    private let testDataBadgeRow = UIView()
    private let inputLabel = UIFactory.makeLabel(text: Copy.pasteOrTypeYourText, style: .subheadline,
                                                 color: Palette.textSecondary)
    private let textView = UITextView()
    private let presetButton = UIFactory.makeButton(title: Copy.writePresetLabel, style: .secondary)
    private let operationStack = UIStackView()
    private let toneHeading = UIFactory.makeLabel(text: Copy.toneHeading, style: .headline)
    private let toneStack = UIStackView()
    private let languageHeading = UIFactory.makeLabel(text: Copy.targetLanguageHeading, style: .headline)
    private let languageStack = UIStackView()
    private let sendButton = UIFactory.makeButton(title: Copy.send, style: .primary)
    private let statusLabel = UIFactory.makeLabel(style: .body, color: Palette.errorText)
    private let writingLabel = UIFactory.makeLabel(text: Copy.writing, style: .body, color: Palette.textPrimary)
    private var retryStateView: RetryStateView?
    private let resultCard: WriteResultCardView
    private let privacyLabel = UIFactory.makeLabel(text: Copy.privacy, style: .footnote, color: Palette.textSecondary)

    private var operationButtons: [WrappingButton] = []
    private var toneButtons: [WrappingButton] = []
    private var languageButtons: [WrappingButton] = []

    // MARK: Init

    init(dependencies: AppDependencies,
         writeService: WriteService,
         speechReader: SpeechReader = SpeechReader()) {
        self.dependencies = dependencies
        self.writeService = writeService
        self.speechReader = speechReader
        self.resultCard = WriteResultCardView(speechReader: speechReader)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.background
        content.install(in: self)
        content.scrollView.keyboardDismissMode = .interactive
        buildContent()

        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)
        presetButton.addTarget(self, action: #selector(presetTapped), for: .touchUpInside)
        resultCard.onRetry = { [weak self] in
            self?.retryRequest()
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        refreshSelections()
        refreshModeControls()
        updateControls()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshModeControls()
    }

    // MARK: - TabActivityStopping

    func stopActivity() {
        resultCard.stopReading()
    }

    // MARK: - Content

    private func buildContent() {
        titleLabel.accessibilityTraits = .header
        content.addArranged(titleLabel)

        buildTestDataBadge()
        content.addArranged(testDataBadgeRow)

        content.addArranged(inputLabel)
        configureTextView()
        content.addArranged(textView)
        content.addArranged(presetButton)

        operationButtons = buildChoice(into: operationStack,
                                       titles: WriteOperation.allCases.map { $0.displayName }) { [weak self] index in
            self?.operation = WriteOperation.allCases[index]
            self?.refreshSelections()
        }
        content.addArranged(operationStack)

        toneHeading.accessibilityTraits = .header
        content.addArranged(toneHeading)
        toneButtons = buildChoice(into: toneStack, titles: Tone.allCases.map { $0.displayName }) { [weak self] index in
            self?.tone = Tone.allCases[index]
            self?.refreshSelections()
        }
        content.addArranged(toneStack)

        languageHeading.accessibilityTraits = .header
        content.addArranged(languageHeading)
        languageButtons = buildChoice(into: languageStack,
                                      titles: TargetLanguage.allCases.map { $0.displayName }) { [weak self] index in
            self?.language = TargetLanguage.allCases[index]
            self?.refreshSelections()
        }
        content.addArranged(languageStack)

        content.addArranged(sendButton)

        statusLabel.isHidden = true
        content.addArranged(statusLabel)
        writingLabel.isHidden = true
        content.addArranged(writingLabel)

        resultCard.translatesAutoresizingMaskIntoConstraints = false
        resultCard.isHidden = true
        content.addArranged(resultCard)

        content.addSpacer(8)
        content.addArranged(privacyLabel)
    }

    private func configureTextView() {
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.font = UIFont.preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = Palette.textPrimary
        textView.tintColor = Palette.primaryButtonBackground
        textView.backgroundColor = Palette.background
        textView.layer.borderWidth = 1.0
        textView.layer.borderColor = Palette.fieldBorder.cgColor
        textView.layer.cornerRadius = 8.0
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        textView.isScrollEnabled = false
        textView.autocorrectionType = .default
        textView.accessibilityLabel = Copy.pasteOrTypeYourText
        textView.delegate = self
        textView.heightAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true

        // Return inserts a newline, so a Done accessory dismisses the keyboard.
        let bar = UIToolbar()
        bar.sizeToFit()
        let flexible = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let done = UIBarButtonItem(title: Copy.done, style: .done, target: self, action: #selector(dismissKeyboard))
        bar.items = [flexible, done]
        textView.inputAccessoryView = bar
    }

    /// Fills `stack` with one wrapping button per title; each tap reports its index.
    private func buildChoice(into stack: UIStackView,
                             titles: [String],
                             onSelect: @escaping (Int) -> Void) -> [WrappingButton] {
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .fill
        stack.distribution = .fill
        stack.spacing = 8
        var buttons: [WrappingButton] = []
        for (index, title) in titles.enumerated() {
            let button = UIFactory.makeButton(title: title, style: .secondary)
            button.accessibilityLabel = title
            choiceHandlers[ObjectIdentifier(button)] = { onSelect(index) }
            button.addTarget(self, action: #selector(choiceTapped(_:)), for: .touchUpInside)
            stack.addArrangedSubview(button)
            buttons.append(button)
        }
        return buttons
    }

    private var choiceHandlers: [ObjectIdentifier: () -> Void] = [:]

    @objc private func choiceTapped(_ sender: UIButton) {
        guard !isRequestInFlight else {
            return
        }
        choiceHandlers[ObjectIdentifier(sender)]?()
    }

    private func buildTestDataBadge() {
        testDataBadgeRow.translatesAutoresizingMaskIntoConstraints = false
        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = Palette.testDataBackground
        badge.layer.cornerRadius = 6.0
        badge.clipsToBounds = true
        let label = UIFactory.makeLabel(text: Copy.testDataMode, style: .subheadline, color: Palette.testDataText)
        badge.addSubview(label)
        testDataBadgeRow.addSubview(badge)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: badge.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -4),
            label.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -10),
            badge.topAnchor.constraint(equalTo: testDataBadgeRow.topAnchor),
            badge.bottomAnchor.constraint(equalTo: testDataBadgeRow.bottomAnchor),
            badge.leadingAnchor.constraint(equalTo: testDataBadgeRow.leadingAnchor),
            badge.trailingAnchor.constraint(lessThanOrEqualTo: testDataBadgeRow.trailingAnchor)
        ])
    }

    // MARK: - State

    /// Marks the selected button in each group and shows only the groups the operation uses.
    private func refreshSelections() {
        mark(operationButtons, titles: WriteOperation.allCases.map { $0.displayName },
             selected: WriteOperation.allCases.firstIndex(of: operation))
        mark(toneButtons, titles: Tone.allCases.map { $0.displayName },
             selected: Tone.allCases.firstIndex(of: tone))
        mark(languageButtons, titles: TargetLanguage.allCases.map { $0.displayName },
             selected: TargetLanguage.allCases.firstIndex(of: language))

        toneHeading.isHidden = !operation.usesTone
        toneStack.isHidden = !operation.usesTone
        languageHeading.isHidden = !operation.usesTargetLanguage
        languageStack.isHidden = !operation.usesTargetLanguage
    }

    private func mark(_ buttons: [WrappingButton], titles: [String], selected: Int?) {
        for (index, button) in buttons.enumerated() {
            let isSelected = index == selected
            let title = isSelected ? "\u{2713} " + titles[index] : titles[index]
            UIView.performWithoutAnimation {
                button.setTitle(title, for: .normal)
                button.layoutIfNeeded()
            }
            button.invalidateIntrinsicContentSize()
            button.accessibilityLabel = titles[index]
            button.accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    /// "Test data mode" label and the Fixture_Preset show only in Fixture_Mode (1.5, 17.3).
    private func refreshModeControls() {
        let isFixture = dependencies.settings.mode == .fixture
        testDataBadgeRow.isHidden = !isFixture
        presetButton.isHidden = !isFixture
    }

    private func updateControls() {
        sendButton.isEnabled = !isRequestInFlight
        presetButton.isEnabled = !isRequestInFlight
        writingLabel.isHidden = !isRequestInFlight
        for button in operationButtons + toneButtons + languageButtons {
            button.isEnabled = !isRequestInFlight
        }
    }

    // MARK: - Actions

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    /// Fills the input and selects Rewrite and Polite, without sending (17.3).
    @objc private func presetTapped() {
        guard !isRequestInFlight else {
            return
        }
        textView.text = Copy.writePresetText
        operation = .rewrite
        tone = .polite
        refreshSelections()
        clearMessages()
    }

    @objc private func sendTapped() {
        guard !isRequestInFlight else {
            return
        }
        dismissKeyboard()
        let trimmed = (textView.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showStatus(Copy.pasteOrTypeTextFirst)
            return
        }
        guard ClippedText.utf16Length(trimmed) <= 4000 else {
            showStatus(Copy.textTooLong)
            return
        }
        let request = WriteRequest.make(op: operation, tone: tone, target: language, text: trimmed)
        requestOperation = operation
        requestLanguage = language
        beginRequest()
        writeService.write(request: request,
                           mode: dependencies.settings.mode,
                           scenario: dependencies.settings.fixtureScenario,
                           baseURL: dependencies.settings.backendURL) { [weak self] result in
            self?.handle(result)
        }
    }

    /// Retry resends the last request unchanged (9.4).
    private func retryRequest() {
        guard !isRequestInFlight else {
            return
        }
        beginRequest()
        writeService.retry(mode: dependencies.settings.mode,
                           scenario: dependencies.settings.fixtureScenario,
                           baseURL: dependencies.settings.backendURL) { [weak self] result in
            self?.handle(result)
        }
    }

    private func beginRequest() {
        isRequestInFlight = true
        clearMessages()
        resultCard.stopReading()
        resultCard.isHidden = true
        updateControls()
        UIAccessibility.post(notification: .announcement, argument: Copy.writing)
    }

    private func handle(_ result: WriteServiceResult) {
        isRequestInFlight = false
        updateControls()
        switch result {
        case .response(let response):
            let readerLanguage: String? = requestOperation == .translate && requestLanguage != .english
                ? requestLanguage.tag : nil
            resultCard.show(response: response, readerLanguage: readerLanguage)
            showCard()
        case .unknown:
            resultCard.showUnknown()
            showCard()
        case .failure(let outcome):
            let hasCode = writeService.hasJudgeCode
            let presentation = ResultPresentation.failure(for: outcome, hasJudgeCode: hasCode, context: .write)
                ?? ResultPresentation.failure(for: .genericError, hasJudgeCode: false, context: .write)
            if let presentation = presentation {
                showRetryState(presentation)
            }
        }
    }

    // MARK: - Messages

    private func showCard() {
        resultCard.isHidden = false
        scrollToVisible(resultCard)
    }

    private func showStatus(_ message: String) {
        retryStateView?.isHidden = true
        statusLabel.text = message
        statusLabel.isHidden = false
        UIAccessibility.post(notification: .layoutChanged, argument: statusLabel)
        scrollToVisible(statusLabel)
    }

    private func showRetryState(_ presentation: FailurePresentation) {
        statusLabel.text = nil
        statusLabel.isHidden = true

        let retryView: RetryStateView
        if let existing = retryStateView {
            retryView = existing
            retryView.configure(with: presentation)
        } else {
            retryView = RetryStateView(presentation: presentation)
            retryView.translatesAutoresizingMaskIntoConstraints = false
            retryView.onRetry = { [weak self] in
                self?.retryRequest()
            }
            retryStateView = retryView
            let stack = content.stackView
            let index = (stack.arrangedSubviews.firstIndex(of: writingLabel) ?? stack.arrangedSubviews.count - 1) + 1
            stack.insertArrangedSubview(retryView, at: index)
        }
        retryView.isHidden = false
        scrollToVisible(retryView)
    }

    private func clearMessages() {
        statusLabel.text = nil
        statusLabel.isHidden = true
        retryStateView?.isHidden = true
    }

    private func scrollToVisible(_ target: UIView) {
        view.layoutIfNeeded()
        let scrollView = content.scrollView
        scrollView.scrollRectToVisible(target.convert(target.bounds, to: scrollView), animated: true)
    }
}
