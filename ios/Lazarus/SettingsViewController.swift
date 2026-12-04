// Settings_Screen: mode choice, Backend_URL, Judge_Invite_Code, Fixture_Scenario, Check Connection,
// and the Privacy_Copy (visual-intelligence Requirements 2.3, 2.4, 2.6, 12.2–12.12, 13.1).
//
// The mode and Fixture_Scenario choices are lists of full-width WrappingButtons that act as radio
// choices (filled = selected, outlined = not selected, plus the `.selected` accessibility trait).
// UISegmentedControl is not used: its segment titles do not wrap, so long titles would truncate at
// the largest accessibility text sizes (14.2).
//
// The screen is a tab root (voice-assistant Requirement 1.4). It never pushes, pops, or assumes a
// navigation controller; it works the same bare or wrapped in one.
//
// The Judge_Invite_Code is never displayed or logged. The screen only shows whether one is stored.
import UIKit
import LazarusKit

final class SettingsViewController: UIViewController, UITextFieldDelegate {

    /// Optional. Called after any stored setting changes (mode, Backend_URL, Fixture_Scenario,
    /// invite code). The owner (for example AppDelegate) may set it; no presenter is required.
    /// Tabs that show the "Test data mode" label refresh it in `viewWillAppear` (12.7).
    var onSettingsChanged: (() -> Void)?

    private let dependencies: AppDependencies
    private var settings: AppSettingsStore { return dependencies.settings }
    private var tokenStore: TokenStore { return dependencies.tokenStore }

    private let content = ScrollingStackView()

    // Mode (12.2, 12.4)
    private let modeHeader = UIFactory.makeLabel(text: Copy.modeLabel, style: .headline)
    private let fixtureModeButton = UIFactory.makeButton(title: Copy.syntheticFixtureMode, style: .secondary)
    private let liveModeButton = UIFactory.makeButton(title: Copy.liveBackend, style: .secondary)
    private let modeMessageLabel = UIFactory.makeLabel(style: .body, color: Palette.errorText)

    // Backend_URL (12.3, 12.5)
    private let backendHeader = UIFactory.makeLabel(text: Copy.backendURLLabel, style: .headline)
    private let backendField = UIFactory.makeTextField(placeholder: Copy.backendURLPlaceholder)
    private let officialCloudButton = UIFactory.makeButton(title: "Use Official Cloud URL", style: .secondary)
    private static let officialCloudURL = "https://iyjuqlx2pmu3kfgnpguupgfuhi0auvkk.lambda-url.us-east-2.on.aws"
    private let backendSaveButton = UIFactory.makeButton(title: Copy.save, style: .primary)
    private let backendClearButton = UIFactory.makeButton(title: Copy.clear, style: .secondary)
    private let backendMessageLabel = UIFactory.makeLabel(style: .body, color: Palette.errorText)

    // Check Connection (12.8–12.12)
    private let checkConnectionButton = UIFactory.makeButton(title: Copy.checkConnection, style: .secondary)
    private let healthMessageLabel = UIFactory.makeLabel(style: .body, color: Palette.textPrimary)
    /// Incremented per health request, so only the latest response updates the screen.
    private var healthRequestID = 0

    // Judge_Invite_Code (2.3, 2.4, 2.6)
    private let judgeHeader = UIFactory.makeLabel(text: Copy.judgeInviteCodeLabel, style: .headline)
    private let judgeField = UIFactory.makeTextField()
    private let judgeSaveButton = UIFactory.makeButton(title: Copy.save, style: .primary)
    private let judgeClearButton = UIFactory.makeButton(title: Copy.clear, style: .secondary)
    private let judgeStatusLabel = UIFactory.makeLabel(style: .body, color: Palette.textSecondary)
    private let judgeMessageLabel = UIFactory.makeLabel(style: .body, color: Palette.errorText)

    // Fixture_Scenario (12.6, 13.1)
    private let scenarioHeader = UIFactory.makeLabel(text: Copy.fixtureScenarioLabel, style: .headline)
    private var scenarioButtons: [(scenario: FixtureScenario, button: WrappingButton)] = []

    // Privacy_Copy (12.2)
    private let privacyLabel = UIFactory.makeLabel(text: Copy.privacy, style: .footnote, color: Palette.textSecondary)

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        super.init(nibName: nil, bundle: nil)
        title = Copy.settings
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        content.install(in: self)
        setUpModeSection()
        setUpBackendSection()
        setUpJudgeSection()
        setUpScenarioSection()
        content.addSpacer(8)
        content.addArranged(privacyLabel)

        backendField.text = settings.backendURL?.absoluteString
        refreshModeButtons()
        refreshScenarioButtons()
        refreshJudgeStatus()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardWillChangeFrame(_:)),
                           name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(keyboardWillHide(_:)),
                           name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshModeButtons()
        refreshScenarioButtons()
        refreshJudgeStatus()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        view.endEditing(true)
    }

    // MARK: - Layout

    private func setUpModeSection() {
        modeHeader.accessibilityTraits = .header
        content.addArranged(modeHeader)
        fixtureModeButton.addTarget(self, action: #selector(fixtureModeTapped), for: .touchUpInside)
        liveModeButton.addTarget(self, action: #selector(liveModeTapped), for: .touchUpInside)
        content.addArranged(fixtureModeButton)
        content.addArranged(liveModeButton)
        setMessage(nil, on: modeMessageLabel)
        content.addArranged(modeMessageLabel)
        content.addSpacer(8)
    }

    private func setUpBackendSection() {
        backendHeader.accessibilityTraits = .header
        content.addArranged(backendHeader)

        backendField.accessibilityLabel = Copy.backendURLLabel
        backendField.keyboardType = .URL
        backendField.autocapitalizationType = .none
        backendField.autocorrectionType = .no
        backendField.spellCheckingType = .no
        backendField.smartDashesType = .no
        backendField.smartQuotesType = .no
        backendField.smartInsertDeleteType = .no
        backendField.textContentType = .URL
        backendField.returnKeyType = .done
        backendField.delegate = self
        content.addArranged(backendField)
        officialCloudButton.addTarget(self, action: #selector(useOfficialCloudTapped), for: .touchUpInside)
        content.addArranged(officialCloudButton)

        backendSaveButton.addTarget(self, action: #selector(saveBackendTapped), for: .touchUpInside)
        backendClearButton.addTarget(self, action: #selector(clearBackendTapped), for: .touchUpInside)
        content.addArranged(backendSaveButton)
        content.addArranged(backendClearButton)
        setMessage(nil, on: backendMessageLabel)
        content.addArranged(backendMessageLabel)

        checkConnectionButton.addTarget(self, action: #selector(checkConnectionTapped), for: .touchUpInside)
        content.addArranged(checkConnectionButton)
        setMessage(nil, on: healthMessageLabel)
        content.addArranged(healthMessageLabel)
        content.addSpacer(8)
    }

    private func setUpJudgeSection() {
        judgeHeader.accessibilityTraits = .header
        content.addArranged(judgeHeader)

        judgeField.accessibilityLabel = Copy.judgeInviteCodeLabel
        judgeField.isSecureTextEntry = true
        judgeField.keyboardType = .asciiCapable
        judgeField.autocapitalizationType = .allCharacters
        judgeField.autocorrectionType = .no
        judgeField.spellCheckingType = .no
        // Invite codes contain hyphens; smart dashes would turn "--" into a dash character.
        judgeField.smartDashesType = .no
        judgeField.smartQuotesType = .no
        judgeField.smartInsertDeleteType = .no
        judgeField.returnKeyType = .done
        judgeField.delegate = self
        content.addArranged(judgeField)

        judgeSaveButton.addTarget(self, action: #selector(saveJudgeTapped), for: .touchUpInside)
        judgeClearButton.addTarget(self, action: #selector(clearJudgeTapped), for: .touchUpInside)
        content.addArranged(judgeSaveButton)
        content.addArranged(judgeClearButton)
        content.addArranged(judgeStatusLabel)
        setMessage(nil, on: judgeMessageLabel)
        content.addArranged(judgeMessageLabel)
        content.addSpacer(8)
    }

    private func setUpScenarioSection() {
        scenarioHeader.accessibilityTraits = .header
        content.addArranged(scenarioHeader)
        for scenario in FixtureScenario.allCases {
            let button = UIFactory.makeButton(title: scenario.displayName, style: .secondary)
            button.addTarget(self, action: #selector(scenarioTapped(_:)), for: .touchUpInside)
            scenarioButtons.append((scenario: scenario, button: button))
            content.addArranged(button)
        }
    }

    // MARK: - Mode (12.4)

    @objc private func fixtureModeTapped() {
        settings.setMode(.fixture)
        setMessage(nil, on: modeMessageLabel)
        refreshModeButtons()
        onSettingsChanged?()
    }

    @objc private func liveModeTapped() {
        if settings.setMode(.live) {
            setMessage(nil, on: modeMessageLabel)
        } else {
            // No valid Backend_URL saved: Fixture_Mode stays selected (12.4).
            showError(Copy.enterHTTPSAddressFirst, on: modeMessageLabel)
        }
        refreshModeButtons()
        onSettingsChanged?()
    }

    private func refreshModeButtons() {
        let mode = settings.mode
        setSelected(mode == .fixture, on: fixtureModeButton)
        setSelected(mode == .live, on: liveModeButton)
    }

    // MARK: - Backend_URL (12.3, 12.5)

    @objc private func saveBackendTapped() {
        view.endEditing(true)
        saveBackendURL()
    }

    /// An invalid entry keeps the previously saved Backend_URL (the typed text stays in the field so
    /// the user can correct it) and shows "Enter an https:// address." (12.3).
    private func saveBackendURL() {
        let text = backendField.text ?? ""
        if settings.saveBackendURL(text) {
            backendField.text = settings.backendURL?.absoluteString
            setMessage(Copy.backendURLSaved, on: backendMessageLabel, color: Palette.textPrimary)
            UIAccessibility.post(notification: .announcement, argument: Copy.backendURLSaved)
            onSettingsChanged?()
        } else {
            showError(Copy.enterHTTPSAddress, on: backendMessageLabel)
        }
    }

    /// One-tap helper: fills and saves the official Backend_URL, then switches to Live mode.
    /// Only runs on an explicit tap; sends nothing.
    @objc private func useOfficialCloudTapped() {
        view.endEditing(true)
        backendField.text = SettingsViewController.officialCloudURL
        saveBackendURL()
        if settings.setMode(.live) {
            setMessage(nil, on: modeMessageLabel)
        }
        refreshModeButtons()
        onSettingsChanged?()
    }
    /// Removes the Backend_URL and switches to Fixture_Mode (12.5).
    @objc private func clearBackendTapped() {
        view.endEditing(true)
        settings.clearBackendURL()
        backendField.text = nil
        setMessage(nil, on: backendMessageLabel)
        setMessage(nil, on: healthMessageLabel)
        setMessage(nil, on: modeMessageLabel)
        healthRequestID += 1
        checkConnectionButton.isEnabled = true
        refreshModeButtons()
        onSettingsChanged?()
    }

    // MARK: - Check Connection (12.8–12.12)

    /// Checks the address in the field, saved or not, so a judge can test it before saving.
    @objc private func checkConnectionTapped() {
        view.endEditing(true)
        guard let url = APIClient.validBackendURL(backendField.text ?? "") else {
            // Nothing is sent (12.12).
            showError(Copy.enterHTTPSAddressFirst, on: healthMessageLabel)
            return
        }
        healthRequestID += 1
        let requestID = healthRequestID
        checkConnectionButton.isEnabled = false
        setMessage(Copy.checking, on: healthMessageLabel, color: Palette.textPrimary)
        UIAccessibility.post(notification: .announcement, argument: Copy.checking)

        // `health` sends no Authorization header (12.8) and completes on the main queue.
        dependencies.apiClient.health(baseURL: url) { [weak self] status in
            guard let self = self, requestID == self.healthRequestID else {
                return
            }
            self.checkConnectionButton.isEnabled = true
            self.showHealth(status)
        }
    }

    private func showHealth(_ status: HealthStatus) {
        switch status.state {
        case .ok:
            if let version = status.apiVersion {
                let message = Copy.healthConnected(apiVersion: version)
                setMessage(message, on: healthMessageLabel, color: Palette.textPrimary)
                UIAccessibility.post(notification: .announcement, argument: message)
            } else {
                showError(Copy.healthUnreachable, on: healthMessageLabel)
            }
        case .degraded:
            showError(Copy.healthDegraded, on: healthMessageLabel)
        case .unusable:
            showError(Copy.healthUnreachable, on: healthMessageLabel)
        }
    }

    // MARK: - Judge_Invite_Code (2.3, 2.4, 2.6)

    @objc private func saveJudgeTapped() {
        view.endEditing(true)
        saveJudgeCode()
    }

    /// A code that does not match the §2 pattern keeps the previous stored value (2.4).
    private func saveJudgeCode() {
        let text = judgeField.text ?? ""
        if tokenStore.saveJudgeCode(text) {
            judgeField.text = nil
            setMessage(nil, on: judgeMessageLabel)
            refreshJudgeStatus()
            UIAccessibility.post(notification: .announcement, argument: Copy.inviteCodeSaved)
            onSettingsChanged?()
        } else {
            showError(Copy.inviteCodeFormatNotValid, on: judgeMessageLabel)
        }
    }

    @objc private func clearJudgeTapped() {
        view.endEditing(true)
        tokenStore.clearJudgeCode()
        judgeField.text = nil
        setMessage(nil, on: judgeMessageLabel)
        refreshJudgeStatus()
        onSettingsChanged?()
    }

    /// Shows only whether a code is stored, never the code itself.
    private func refreshJudgeStatus() {
        setMessage(tokenStore.hasJudgeCode ? Copy.inviteCodeSaved : nil,
                   on: judgeStatusLabel, color: Palette.textSecondary)
    }

    // MARK: - Fixture_Scenario (12.6, 13.1)

    @objc private func scenarioTapped(_ sender: UIButton) {
        guard let entry = scenarioButtons.first(where: { $0.button === sender }) else {
            return
        }
        settings.fixtureScenario = entry.scenario
        refreshScenarioButtons()
        onSettingsChanged?()
    }

    private func refreshScenarioButtons() {
        let selected = settings.fixtureScenario
        for entry in scenarioButtons {
            setSelected(entry.scenario == selected, on: entry.button)
        }
    }

    // MARK: - UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        if textField === backendField {
            saveBackendURL()
        } else if textField === judgeField {
            saveJudgeCode()
        }
        return false
    }

    // MARK: - Keyboard

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let value = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else {
            return
        }
        let keyboardFrame = view.convert(value.cgRectValue, from: nil)
        let overlap = max(0, view.bounds.maxY - keyboardFrame.minY)
        // The scroll view already adds the bottom safe area automatically.
        setKeyboardInset(max(0, overlap - view.safeAreaInsets.bottom))
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        setKeyboardInset(0)
    }

    private func setKeyboardInset(_ inset: CGFloat) {
        let scrollView = content.scrollView
        scrollView.contentInset.bottom = inset
        scrollView.scrollIndicatorInsets.bottom = inset
    }

    // MARK: - Helpers

    /// Filled = selected, outlined = not selected; VoiceOver reads "Selected" from the trait.
    private func setSelected(_ selected: Bool, on button: WrappingButton) {
        button.style = selected ? .primary : .secondary
        button.accessibilityTraits = selected ? [.button, .selected] : [.button]
    }

    /// Sets the text and hides the label when there is none, so empty labels take no space.
    private func setMessage(_ message: String?, on label: UILabel, color: UIColor = Palette.errorText) {
        label.text = message
        label.textColor = color
        label.isHidden = (message == nil)
    }

    private func showError(_ message: String, on label: UILabel) {
        setMessage(message, on: label, color: Palette.errorText)
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}
