// The Preview_Screen: the Upload_JPEG, "Send for Analysis", and "Choose Again".
// Requirements 3.6, 3.7, 3.9, 10.3, 13.2, 14.1, 14.2.
import UIKit
import LazarusKit

/// Shows the downscaled Upload_JPEG and sends it only when the user taps "Send for Analysis"
/// (3.7). While a request is in flight it shows a spinner with "Checking…" and disables Send
/// (3.9). A validated result or the Unknown_Result pushes the Result_Card; a request failure
/// shows the Retry_State in place, and Retry resends the same bytes through the active mode
/// (10.3). Every request reads the mode, Backend_URL, and Fixture_Scenario at tap time (13.2).
///
/// Leaving the screen ("Choose Again", "Choose Another Photo", or the back button) drops the
/// bytes from `AnalysisService` and ignores any late completion. Pushing the Result_Card keeps
/// them, so the user can come back and send again.
///
/// `onChooseAgain` owns navigation: it must return to the home screen (for example
/// `popToViewController(home, animated:)`) and may present the image picker again.
final class PreviewViewController: UIViewController, UITextFieldDelegate {

    private let jpeg: Data
    private let dependencies: AppDependencies
    private let onChooseAgain: () -> Void

    private var analysisService: AnalysisService { return dependencies.analysisService }
    private var settings: AppSettingsStore { return dependencies.settings }

    /// True from a Send or Retry tap until its completion arrives. Blocks double sends.
    private var isRequestInFlight = false
    /// Bumped when the user leaves, so a completion from an earlier request is ignored.
    private var requestGeneration = 0
    /// Set once the bytes have been dropped; nothing more is sent from this screen.
    private var hasLeft = false

    private let content = ScrollingStackView()
    private let imageView = UIImageView()
    private let statusRow = UIStackView()
    private let activityIndicator = UIActivityIndicatorView(style: .gray)
    private let checkingLabel = UIFactory.makeLabel(text: Copy.checking, style: .body, color: Palette.textPrimary)
    private let questionField = UIFactory.makeTextField(placeholder: "Ask a question about this photo (optional)")
    private let sendButton = UIFactory.makeButton(title: Copy.sendForAnalysis, style: .primary)
    private let chooseAgainButton = UIFactory.makeButton(title: Copy.chooseAgain, style: .secondary)
    private var retryStateView: RetryStateView?

    init(jpeg: Data, dependencies: AppDependencies, onChooseAgain: @escaping () -> Void) {
        self.jpeg = jpeg
        self.dependencies = dependencies
        self.onChooseAgain = onChooseAgain
        super.init(nibName: nil, bundle: nil)
        // Stored only; nothing is sent before the user taps "Send for Analysis" (3.7).
        dependencies.analysisService.setUploadJPEG(jpeg)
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

        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)
        chooseAgainButton.addTarget(self, action: #selector(chooseAgainTapped), for: .touchUpInside)
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        // Removed from the navigation stack by the back button or a pop from the Result_Card.
        if parent == nil {
            leaveScreen()
        }
    }

    // MARK: - Content

    private func buildContent() {
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.backgroundColor = Palette.background
        imageView.image = UIImage(data: jpeg)
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = Copy.selectedPhoto
        imageView.accessibilityTraits = .image
        content.addArranged(imageView)
        constrainImageHeight()

        statusRow.translatesAutoresizingMaskIntoConstraints = false
        statusRow.axis = .horizontal
        statusRow.alignment = .center
        statusRow.spacing = 12
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        activityIndicator.hidesWhenStopped = false
        activityIndicator.color = Palette.textSecondary
        activityIndicator.isAccessibilityElement = false
        activityIndicator.setContentHuggingPriority(.required, for: .horizontal)
        activityIndicator.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusRow.addArrangedSubview(activityIndicator)
        statusRow.addArrangedSubview(checkingLabel)
        statusRow.isHidden = true
        content.addArranged(statusRow)

        questionField.backgroundColor = Palette.cardSurface
        questionField.returnKeyType = .done
        questionField.delegate = self
        content.addArranged(questionField)

        content.addArranged(sendButton)
        content.addArranged(chooseAgainButton)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    /// The image is as tall as its aspect ratio needs at full width, capped at 45% of the
    /// visible height so the buttons stay on screen. The page scrolls if text sizes push them down.
    private func constrainImageHeight() {
        var ratio: CGFloat = 0.75
        if let image = imageView.image, image.size.width > 0, image.size.height > 0 {
            ratio = image.size.height / image.size.width
        }
        let aspect = imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: ratio)
        aspect.priority = .defaultHigh
        let maxHeight = imageView.heightAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.heightAnchor,
                                                          multiplier: 0.45)
        let minHeight = imageView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        NSLayoutConstraint.activate([aspect, maxHeight, minHeight])
    }

    // MARK: - Actions

    @objc private func sendTapped() {
        startRequest(isRetry: false)
    }

    @objc private func chooseAgainTapped() {
        leaveScreen()
        onChooseAgain()
    }

    // MARK: - Request

    /// Sends the stored Upload_JPEG with the settings current at tap time (13.2). Retry goes
    /// through `AnalysisService.retry`, which resends the same bytes (10.3).
    private func startRequest(isRetry: Bool) {
        guard !isRequestInFlight, !hasLeft else {
            return
        }
        if analysisService.uploadJPEG != jpeg {
            analysisService.setUploadJPEG(jpeg)
        }
        setLoading(true)

        let generation = requestGeneration
        let completion: (AnalysisResult) -> Void = { [weak self] result in
            guard let self = self, self.requestGeneration == generation, !self.hasLeft else {
                return
            }
            self.handle(result)
        }

        questionField.resignFirstResponder()
        let mode = settings.mode
        let scenario = settings.fixtureScenario
        let baseURL = settings.backendURL
        if isRetry {
            analysisService.retry(mode: mode, scenario: scenario, baseURL: baseURL, completion: completion)
        } else {
            analysisService.analyze(mode: mode,
                                    scenario: scenario,
                                    baseURL: baseURL,
                                    question: questionField.text,
                                    completion: completion)
        }
    }

    private func handle(_ result: AnalysisResult) {
        setLoading(false)
        switch result {
        case .response(let response):
            showResult(response)
        case .failure(let outcome):
            let presentation = ResultPresentation.failure(for: outcome,
                                                          hasJudgeCode: analysisService.hasJudgeCode)
                ?? ResultPresentation.failure(for: .genericError, hasJudgeCode: false)
            if let presentation = presentation {
                showRetryState(presentation)
            }
        }
    }

    private func showResult(_ response: ExplainResponse) {
        guard let navigationController = navigationController,
              navigationController.topViewController === self else {
            return
        }
        let card = ResultCardViewController(response: response, dependencies: dependencies) { [weak self] in
            guard let self = self else {
                return
            }
            self.leaveScreen()
            self.onChooseAgain()
        }
        navigationController.pushViewController(card, animated: true)
    }

    private func showRetryState(_ presentation: FailurePresentation) {
        let retryView: RetryStateView
        if let existing = retryStateView {
            retryView = existing
            retryView.configure(with: presentation)
        } else {
            retryView = RetryStateView(presentation: presentation)
            retryView.translatesAutoresizingMaskIntoConstraints = false
            retryView.onRetry = { [weak self] in
                self?.startRequest(isRetry: true)
            }
            retryView.onChooseAgain = { [weak self] in
                self?.chooseAgainTapped()
            }
            retryStateView = retryView
            let stack = content.stackView
            let index = stack.arrangedSubviews.firstIndex(of: sendButton) ?? stack.arrangedSubviews.count
            stack.insertArrangedSubview(retryView, at: index)
        }
        retryView.isHidden = false

        view.layoutIfNeeded()
        let scrollView = content.scrollView
        scrollView.scrollRectToVisible(retryView.convert(retryView.bounds, to: scrollView), animated: true)
    }

    // MARK: - Loading state (3.9)

    private func setLoading(_ loading: Bool) {
        isRequestInFlight = loading
        sendButton.isEnabled = !loading
        statusRow.isHidden = !loading
        if loading {
            retryStateView?.isHidden = true
            activityIndicator.startAnimating()
            UIAccessibility.post(notification: .announcement, argument: Copy.checking)
        } else {
            activityIndicator.stopAnimating()
        }
    }

    // MARK: - Leaving

    /// Drops the Upload_JPEG from memory and ignores any request still in flight. Runs once.
    private func leaveScreen() {
        guard !hasLeft else {
            return
        }
        hasLeft = true
        requestGeneration += 1
        if isViewLoaded {
            setLoading(false)
        } else {
            isRequestInFlight = false
        }
        // Another Preview_Screen may already hold newer bytes; only drop our own.
        if analysisService.uploadJPEG == jpeg {
            analysisService.clear()
        }
    }
}
