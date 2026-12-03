// The Voice tab: Talk/Done, a typed question field, Ask, and the spoken reply.
// voice-assistant Requirements 1.5–1.7, 4.1, 4.4, 4.6–4.9, 5.1–5.6, 6.9, 8.1–8.7, 9.1, 9.3, 9.5, 9.6,
// 17.2, 18.1, 18.2. The Review Reminder / Review Event controls arrive with task 11.3.
import UIKit
import LazarusKit

/// Voice_Screen. Nothing starts without a tap: no microphone or speech access before Talk, no
/// request before Done (non-empty Transcript) or Ask, and no listening on Retry.
///
/// State (field text, the last reply) lives in this instance, so it survives tab switches (1.7).
/// `stopActivity()` stops the Speech_Reader and cancels any Listening_Session without sending (1.6).
///
/// Voice input failures and request failures are shown but never read aloud. Only a displayed
/// Ask_Response (including the Ask_Unknown_Result) is read aloud, once, automatically (8.2).
final class VoiceViewController: UIViewController, UITextFieldDelegate, TabActivityStopping {

    /// The reply on screen, or nil. Task 11.3 reads it when it builds the review control.
    private(set) var lastResponse: AskResponse?

    private let dependencies: AppDependencies
    private let askService: AskService
    private let listener: SpeechListening
    private let speechReader: SpeechReader

    private enum ListeningState {
        case idle
        /// Talk tapped; waiting on permission prompts or the recognizer.
        case starting
        case listening
        /// Done tapped; waiting for the final Transcript.
        case stopping
    }

    private var listeningState = ListeningState.idle
    private var isRequestInFlight = false
    /// The text of the last reply or failure, for "You said: <text>".
    private var lastSentText = ""

    // MARK: Views

    private let content = ScrollingStackView()
    private let titleLabel = UIFactory.makeLabel(text: Copy.tabVoice, style: .title1, color: Palette.textPrimary)
    private let testDataBadgeRow = UIView()
    private let talkButton = UIFactory.makeButton(title: Copy.talk, style: .primary)
    private let listeningLabel = UIFactory.makeLabel(text: Copy.listening, style: .headline, color: Palette.textPrimary)
    private let partialLabel = UIFactory.makeLabel(style: .body, color: Palette.textPrimary)
    private let fieldLabel = UIFactory.makeLabel(text: Copy.orTypeYourQuestion, style: .subheadline,
                                                 color: Palette.textSecondary)
    private let questionField = UIFactory.makeTextField()
    private let presetButton = UIFactory.makeButton(title: Copy.voicePresetLabel, style: .secondary)
    private let askButton = UIFactory.makeButton(title: Copy.ask, style: .primary)
    private let statusLabel = UIFactory.makeLabel(style: .body, color: Palette.textPrimary)
    private let checkingLabel = UIFactory.makeLabel(text: Copy.checking, style: .body, color: Palette.textPrimary)
    private var retryStateView: RetryStateView?
    private let privacyLabel = UIFactory.makeLabel(text: Copy.privacy, style: .footnote, color: Palette.textSecondary)

    /// Holds the reply: "You said", Test data label, sentences, action area, Read Aloud.
    private let resultStack = UIStackView()
    private let youSaidLabel = UIFactory.makeLabel(style: .body, color: Palette.textSecondary)
    private let testDataLabelRow = UIView()
    private let sentencesStack = UIStackView()
    /// Action text (7.11) and clarification text (7.12). Task 11.3 adds the Review control here.
    private let actionStack = UIStackView()
    private let readAloudButton = UIFactory.makeButton(title: Copy.readAloud, style: .secondary)

    // MARK: Init

    init(dependencies: AppDependencies,
         askService: AskService,
         speechListener: SpeechListening,
         speechReader: SpeechReader = SpeechReader()) {
        self.dependencies = dependencies
        self.askService = askService
        self.listener = speechListener
        self.speechReader = speechReader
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
        buildContent()

        talkButton.addTarget(self, action: #selector(talkTapped), for: .touchUpInside)
        askButton.addTarget(self, action: #selector(askTapped), for: .touchUpInside)
        presetButton.addTarget(self, action: #selector(presetTapped), for: .touchUpInside)
        readAloudButton.addTarget(self, action: #selector(readAloudTapped), for: .touchUpInside)
        questionField.delegate = self

        speechReader.onStateChange = { [weak self] speaking in
            self?.updateReadAloudTitle(speaking: speaking)
        }
        listener.onStart = { [weak self] in
            self?.listenerDidStart()
        }
        listener.onPartial = { [weak self] text in
            self?.listenerDidReceivePartial(text)
        }
        listener.onFinish = { [weak self] reason, transcript in
            self?.listenerDidFinish(reason, transcript: transcript)
        }
        refreshModeControls()
        updateControls()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Shown or hidden to match the current mode on every appearance (1.5).
        refreshModeControls()
    }

    // MARK: - TabActivityStopping (1.6)

    func stopActivity() {
        speechReader.stop()
        listener.cancel()
        listeningState = .idle
        partialLabel.text = nil
        if isViewLoaded {
            updateControls()
        }
    }

    // MARK: - Content

    private func buildContent() {
        titleLabel.accessibilityTraits = .header
        content.addArranged(titleLabel)

        buildTestDataBadge()
        content.addArranged(testDataBadgeRow)

        content.addArranged(talkButton)

        listeningLabel.isHidden = true
        content.addArranged(listeningLabel)
        partialLabel.isHidden = true
        content.addArranged(partialLabel)

        content.addArranged(fieldLabel)
        questionField.accessibilityLabel = Copy.orTypeYourQuestion
        questionField.autocorrectionType = .default
        questionField.returnKeyType = .done
        content.addArranged(questionField)

        content.addArranged(presetButton)
        content.addArranged(askButton)

        statusLabel.isHidden = true
        content.addArranged(statusLabel)
        checkingLabel.isHidden = true
        content.addArranged(checkingLabel)

        buildResultStack()
        content.addArranged(resultStack)

        content.addSpacer(8)
        content.addArranged(privacyLabel)
    }

    private func buildResultStack() {
        resultStack.translatesAutoresizingMaskIntoConstraints = false
        resultStack.axis = .vertical
        resultStack.alignment = .fill
        resultStack.distribution = .fill
        resultStack.spacing = 12
        resultStack.isHidden = true

        for group in [sentencesStack, actionStack] {
            group.translatesAutoresizingMaskIntoConstraints = false
            group.axis = .vertical
            group.alignment = .fill
            group.distribution = .fill
            group.spacing = 8
        }
        buildTestDataLabelRow()

        resultStack.addArrangedSubview(youSaidLabel)
        resultStack.addArrangedSubview(testDataLabelRow)
        resultStack.addArrangedSubview(sentencesStack)
        resultStack.addArrangedSubview(actionStack)
        resultStack.addArrangedSubview(readAloudButton)
    }

    /// A badge sized to its text, leading aligned.
    private func makeBadge(text: String) -> UIView {
        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = Palette.testDataBackground
        badge.layer.cornerRadius = 6.0
        badge.clipsToBounds = true

        let label = UIFactory.makeLabel(text: text, style: .subheadline, color: Palette.testDataText)
        badge.addSubview(label)

        let row = UIView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.backgroundColor = .clear
        row.addSubview(badge)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: badge.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: badge.bottomAnchor, constant: -4),
            label.leadingAnchor.constraint(equalTo: badge.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: badge.trailingAnchor, constant: -10),

            badge.topAnchor.constraint(equalTo: row.topAnchor),
            badge.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            badge.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            badge.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor)
        ])
        return row
    }

    private func buildTestDataBadge() {
        testDataBadgeRow.translatesAutoresizingMaskIntoConstraints = false
        let inner = makeBadge(text: Copy.testDataMode)
        testDataBadgeRow.addSubview(inner)
        pin(inner, to: testDataBadgeRow)
    }

    private func buildTestDataLabelRow() {
        testDataLabelRow.translatesAutoresizingMaskIntoConstraints = false
        let inner = makeBadge(text: Copy.testDataLabel)
        testDataLabelRow.addSubview(inner)
        pin(inner, to: testDataLabelRow)
    }

    private func pin(_ child: UIView, to parent: UIView) {
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
        ])
    }

    /// "Test data mode" label and the Fixture_Preset show only in Fixture_Mode (1.5, 17.2).
    private func refreshModeControls() {
        let isFixture = dependencies.settings.mode == .fixture
        testDataBadgeRow.isHidden = !isFixture
        presetButton.isHidden = !isFixture
    }

    /// Enables and titles the controls from the current state (4.4, 6.9).
    private func updateControls() {
        let title = listeningState == .listening ? Copy.done : Copy.talk
        if talkButton.title(for: .normal) != title {
            UIView.performWithoutAnimation {
                talkButton.setTitle(title, for: .normal)
                talkButton.layoutIfNeeded()
            }
            talkButton.invalidateIntrinsicContentSize()
        }
        let talkAllowed = !isRequestInFlight && (listeningState == .idle || listeningState == .listening)
        talkButton.isEnabled = talkAllowed
        askButton.isEnabled = !isRequestInFlight && listeningState == .idle
        presetButton.isEnabled = !isRequestInFlight && listeningState == .idle

        let showListening = listeningState == .listening || listeningState == .stopping
        listeningLabel.isHidden = !showListening
        partialLabel.isHidden = !showListening || (partialLabel.text ?? "").isEmpty
        checkingLabel.isHidden = !isRequestInFlight
    }

    // MARK: - Actions

    @objc private func talkTapped() {
        switch listeningState {
        case .listening:
            // Done: the final Transcript arrives through onFinish (4.5).
            listeningState = .stopping
            updateControls()
            listener.stop()
        case .idle:
            guard !isRequestInFlight else {
                return
            }
            questionField.resignFirstResponder()
            clearMessages()
            // The reader stops before recording starts (4.9).
            speechReader.stop()
            listeningState = .starting
            partialLabel.text = nil
            updateControls()
            listener.start()
        case .starting, .stopping:
            return
        }
    }

    @objc private func askTapped() {
        guard !isRequestInFlight, listeningState == .idle else {
            return
        }
        questionField.resignFirstResponder()
        let text = (questionField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            showStatus(Copy.typeOrSayQuestionFirst)
            return
        }
        send(text)
    }

    /// Fills the field without sending (17.2).
    @objc private func presetTapped() {
        questionField.text = Copy.voicePresetText
        clearMessages()
    }

    @objc private func readAloudTapped() {
        if speechReader.isSpeaking {
            speechReader.stop()
        } else if let response = lastResponse {
            speechReader.speak(response.sentences)
        }
        updateReadAloudTitle(speaking: speechReader.isSpeaking)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    // MARK: - Listening callbacks

    private func listenerDidStart() {
        guard listeningState == .starting else {
            return
        }
        listeningState = .listening
        partialLabel.text = nil
        updateControls()
        UIAccessibility.post(notification: .announcement, argument: Copy.listening)
    }

    private func listenerDidReceivePartial(_ text: String) {
        guard listeningState == .listening else {
            return
        }
        partialLabel.text = text
        updateControls()
    }

    private func listenerDidFinish(_ reason: SpeechListenerFinishReason, transcript: String) {
        listeningState = .idle
        partialLabel.text = nil
        updateControls()

        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        switch reason {
        case .userStopped:
            if trimmed.isEmpty {
                showStatus(Copy.didNotCatchThat)             // 4.8
            } else {
                questionField.text = trimmed                 // kept if the request fails (9.6)
                send(trimmed)                                // 4.6
            }
        case .timeLimit:
            if trimmed.isEmpty {
                showStatus(Copy.didNotCatchThat)             // 4.8
            } else {
                questionField.text = trimmed                 // 4.7
                showStatus(Copy.listeningStoppedAtLimit)
            }
        case .recognitionError, .interrupted, .audioError:
            if !trimmed.isEmpty {
                questionField.text = trimmed                 // 5.3
            }
            showStatus(Copy.voiceInputStopped)
        case .denied, .restricted:
            showStatus(Copy.voiceInputOff)                   // 5.1
        case .recognizerUnavailable:
            showStatus(Copy.voiceInputNotAvailable)          // 5.2
        }
    }

    // MARK: - Request

    private func send(_ text: String) {
        lastSentText = text
        beginRequest()
        askService.ask(text: text,
                       mode: dependencies.settings.mode,
                       scenario: dependencies.settings.fixtureScenario,
                       baseURL: dependencies.settings.backendURL) { [weak self] result in
            self?.handle(result)
        }
    }

    /// Retry resends the same text and History with a fresh `clientNow`; no listening (9.3).
    private func retryRequest() {
        guard !isRequestInFlight else {
            return
        }
        beginRequest()
        askService.retry(mode: dependencies.settings.mode,
                         scenario: dependencies.settings.fixtureScenario,
                         baseURL: dependencies.settings.backendURL) { [weak self] result in
            self?.handle(result)
        }
    }

    private func beginRequest() {
        isRequestInFlight = true
        clearMessages()
        speechReader.stop()
        resultStack.isHidden = true
        lastResponse = nil
        updateControls()
        UIAccessibility.post(notification: .announcement, argument: Copy.checking)
    }

    private func handle(_ result: AskServiceResult) {
        isRequestInFlight = false
        updateControls()
        switch result {
        case .response(let response), .unknown(let response):
            showReply(response)
        case .failure(let outcome):
            let presentation = ResultPresentation.failure(for: outcome,
                                                          hasJudgeCode: askService.hasJudgeCode,
                                                          context: .voice)
                ?? ResultPresentation.failure(for: .genericError, hasJudgeCode: false, context: .voice)
            if let presentation = presentation {
                showRetryState(presentation)
            }
        }
    }

    // MARK: - Reply (8.1–8.7)

    private func showReply(_ response: AskResponse) {
        lastResponse = response
        youSaidLabel.text = Copy.youSaidPrefix + lastSentText
        testDataLabelRow.isHidden = response.source != .fixture

        clear(sentencesStack)
        for sentence in response.sentences {
            sentencesStack.addArrangedSubview(UIFactory.makeLabel(text: sentence, style: .body))
        }
        populateActionArea(for: response)
        updateReadAloudTitle(speaking: false)
        resultStack.isHidden = false

        view.layoutIfNeeded()
        let scrollView = content.scrollView
        scrollView.scrollRectToVisible(resultStack.convert(resultStack.bounds, to: scrollView), animated: true)
        UIAccessibility.post(notification: .layoutChanged, argument: youSaidLabel)

        // Read aloud once, automatically (8.2). Skipped when the user already left the tab (1.6).
        if view.window != nil {
            speechReader.speak(response.sentences)
        }
    }

    /// Action text (7.11), clarification text (7.12), then the "Review Reminder" / "Review Event"
    /// control (8.6) for a present action.
    private func populateActionArea(for response: AskResponse) {
        clear(actionStack)
        actionStack.isHidden = true
        if let action = response.action {
            actionStack.addArrangedSubview(UIFactory.makeLabel(text: ResultPresentation.actionSummary(action),
                                                               style: .body))
            actionStack.isHidden = false
        }
        if let clarification = response.needsClarification {
            actionStack.addArrangedSubview(UIFactory.makeLabel(
                text: ResultPresentation.clarificationText(clarification), style: .body))
            actionStack.isHidden = false
        }
        if let action = response.action {
            let title = action.type == .reminder ? Copy.reviewReminder : Copy.reviewEvent
            let button = UIFactory.makeButton(title: title, style: .primary)
            button.accessibilityLabel = title
            button.addTarget(self, action: #selector(reviewTapped), for: .touchUpInside)
            actionStack.addArrangedSubview(button)
            actionStack.isHidden = false
        }
    }

    /// Opens the Confirmation_Card with the displayed Ask_Response as the Action_Source (8.8).
    /// Nothing is saved and no permission is requested until Save in the card.
    @objc private func reviewTapped() {
        guard let response = lastResponse, let source = ConfirmationSource(response) else {
            return
        }
        ConfirmationCardViewController.present(from: self, source: source, dependencies: dependencies)
    }

    private func clear(_ stack: UIStackView) {
        for subview in stack.arrangedSubviews {
            stack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
    }

    private func updateReadAloudTitle(speaking: Bool) {
        let title = speaking ? Copy.stopReading : Copy.readAloud
        guard readAloudButton.title(for: .normal) != title else {
            return
        }
        UIView.performWithoutAnimation {
            readAloudButton.setTitle(title, for: .normal)
            readAloudButton.layoutIfNeeded()
        }
        readAloudButton.invalidateIntrinsicContentSize()
    }

    // MARK: - Messages and failures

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
            let index = (stack.arrangedSubviews.firstIndex(of: checkingLabel) ?? stack.arrangedSubviews.count - 1) + 1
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
