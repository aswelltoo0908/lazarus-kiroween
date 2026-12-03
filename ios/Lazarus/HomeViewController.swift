// The home screen: "Choose from Library", "Take Photo", the Privacy_Copy, a "Test data mode" label
// while Fixture_Mode is active, and the Settings navigation item.
// Requirements 3.1–3.6, 3.8, 4.1, 4.2, 4.5–4.7, 12.7, 14.1, 14.2.
import UIKit
import MobileCoreServices
import LazarusKit

/// Presents `UIImagePickerController` only after a tap (3.2, 3.3, 3.8). The photo library is
/// reached through the picker alone: no PhotoKit and no photo permission request.
///
/// A picked or captured image goes through `ImageDownscaler` in both modes (4.7): from the
/// picker's `.imageURL` when present (4.1), else from `.originalImage` (4.2). The image and the
/// Upload_JPEG live only in local variables and closures; this screen keeps neither after it
/// pushes the Preview_Screen. A preparation failure shows the 4.5 or 4.6 message with
/// "Choose Again", which clears the message and leaves the user on this screen to pick again.
final class HomeViewController: UIViewController, UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private let dependencies: AppDependencies
    private let downscaler = ImageDownscaler()

    private let content = ScrollingStackView()
    private let appNameLabel = UIFactory.makeLabel(text: Copy.appName, style: .title1, color: Palette.textPrimary)
    private let testDataBadgeRow = UIView()
    private let chooseFromLibraryButton = UIFactory.makeButton(title: Copy.chooseFromLibrary, style: .primary)
    private let takePhotoButton = UIFactory.makeButton(title: Copy.takePhoto, style: .secondary)
    /// Camera or photo library unavailable (3.4).
    private let statusLabel = UIFactory.makeLabel(style: .body, color: Palette.textPrimary)
    /// Image-preparation failure with "Choose Again" (4.5, 4.6). Created on first use.
    private var retryStateView: RetryStateView?
    private let privacyLabel = UIFactory.makeLabel(text: Copy.privacy, style: .footnote, color: Palette.textSecondary)
    private var settingsItem: UIBarButtonItem?

    // MARK: Photo preparation state

    /// True from a pick until the Preview_Screen is pushed or the failure is shown.
    private var isPreparingPhoto = false
    /// True while the picker's dismissal animation runs; the next push waits for it.
    private var isDismissingPicker = false
    /// Held until the downscale finishes, so the picker's temporary `.imageURL` file stays in place.
    private var pickerDuringPreparation: UIImagePickerController?
    /// The downscale result, held only until the picker has finished dismissing.
    private var pendingPreparation: Result<Data, ImageDownscalerError>?

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        super.init(nibName: nil, bundle: nil)
        // The Preview_Screen's back button reads "Lazarus".
        navigationItem.backBarButtonItem = UIBarButtonItem(title: Copy.appName, style: .plain,
                                                           target: nil, action: nil)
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

        let item = UIBarButtonItem(title: Copy.settings, style: .plain, target: self,
                                   action: #selector(settingsTapped))
        navigationItem.rightBarButtonItem = item
        settingsItem = item

        chooseFromLibraryButton.addTarget(self, action: #selector(chooseFromLibraryTapped), for: .touchUpInside)
        takePhotoButton.addTarget(self, action: #selector(takePhotoTapped), for: .touchUpInside)
        refreshTestDataBadge()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        styleNavigationBar()
        refreshTestDataBadge()
    }

    // MARK: - Content

    private func buildContent() {
        appNameLabel.accessibilityTraits = .header
        content.addArranged(appNameLabel)

        buildTestDataBadge()
        content.addArranged(testDataBadgeRow)

        content.addArranged(chooseFromLibraryButton)
        content.addArranged(takePhotoButton)

        statusLabel.isHidden = true
        content.addArranged(statusLabel)

        content.addSpacer(8)
        content.addArranged(privacyLabel)
    }

    /// The "Test data mode" badge, sized to its text and aligned to the leading edge (12.7).
    private func buildTestDataBadge() {
        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = Palette.testDataBackground
        badge.layer.cornerRadius = 6.0
        badge.clipsToBounds = true

        let label = UIFactory.makeLabel(text: Copy.testDataMode, style: .subheadline, color: Palette.testDataText)
        badge.addSubview(label)

        testDataBadgeRow.translatesAutoresizingMaskIntoConstraints = false
        testDataBadgeRow.backgroundColor = .clear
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

    /// Shows "Test data mode" exactly while Fixture_Mode is active (12.7).
    private func refreshTestDataBadge() {
        testDataBadgeRow.isHidden = dependencies.settings.mode != .fixture
    }

    /// Explicit Palette colors; `UINavigationBarAppearance` is iOS 13+ and not used.
    private func styleNavigationBar() {
        guard let bar = navigationController?.navigationBar else {
            return
        }
        bar.barTintColor = Palette.background
        bar.tintColor = Palette.secondaryButtonText
        bar.titleTextAttributes = [NSAttributedString.Key.foregroundColor: Palette.textPrimary]
    }

    // MARK: - Actions

    @objc private func settingsTapped() {
        guard !isPreparingPhoto, let navigationController = navigationController,
              navigationController.topViewController === self else {
            return
        }
        clearMessages()
        let settingsScreen = SettingsViewController(dependencies: dependencies)
        settingsScreen.onSettingsChanged = { [weak self] in
            self?.refreshTestDataBadge()
        }
        navigationController.pushViewController(settingsScreen, animated: true)
    }

    @objc private func chooseFromLibraryTapped() {
        clearMessages()
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            showStatus(Copy.photoLibraryUnavailable)
            return
        }
        presentPicker(sourceType: .photoLibrary)
    }

    @objc private func takePhotoTapped() {
        clearMessages()
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            // Stays on the home screen (3.4).
            showStatus(Copy.cameraUnavailable)
            return
        }
        presentPicker(sourceType: .camera)
    }

    private func presentPicker(sourceType: UIImagePickerController.SourceType) {
        guard !isPreparingPhoto, presentedViewController == nil else {
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.mediaTypes = [kUTTypeImage as String]
        picker.allowsEditing = false
        if sourceType == .camera {
            picker.cameraCaptureMode = .photo
        }
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    // MARK: - UIImagePickerControllerDelegate

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        // Nothing was read from the picker, so no image is retained (3.5).
        picker.dismiss(animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        guard !isPreparingPhoto else {
            picker.dismiss(animated: true, completion: nil)
            return
        }
        beginPreparation(keeping: picker)

        let completion: (Result<Data, ImageDownscalerError>) -> Void = { [weak self] result in
            self?.preparationFinished(result)
        }
        if let imageURL = info[.imageURL] as? URL {
            // ImageIO thumbnail from the file; the full bitmap is never decoded (4.1).
            downscaler.makeUploadJPEG(from: imageURL, completion: completion)
        } else if let image = info[.originalImage] as? UIImage {
            // Camera capture: one redraw, then the downscaler drops the full-size image (4.2).
            downscaler.makeUploadJPEG(from: image, completion: completion)
        } else {
            preparationFinished(.failure(.unreadable))
        }

        picker.dismiss(animated: true) { [weak self] in
            self?.pickerDidDismiss()
        }
    }

    // MARK: - Photo preparation (4.1, 4.2, 4.5–4.7)

    private func beginPreparation(keeping picker: UIImagePickerController) {
        isPreparingPhoto = true
        isDismissingPicker = true
        pickerDuringPreparation = picker
        pendingPreparation = nil
        clearMessages()
        setControlsEnabled(false)
    }

    private func preparationFinished(_ result: Result<Data, ImageDownscalerError>) {
        pickerDuringPreparation = nil
        pendingPreparation = result
        deliverPreparationIfReady()
    }

    private func pickerDidDismiss() {
        isDismissingPicker = false
        deliverPreparationIfReady()
    }

    /// Runs once both the downscale and the picker dismissal have finished.
    private func deliverPreparationIfReady() {
        guard isPreparingPhoto, !isDismissingPicker, let result = pendingPreparation else {
            return
        }
        pendingPreparation = nil
        isPreparingPhoto = false
        setControlsEnabled(true)

        switch result {
        case .success(let jpeg):
            // Both modes go through the downscaler and then the Preview_Screen (4.7).
            showPreview(jpeg)
        case .failure(let error):
            switch error {
            case .tooLarge:
                showPreparationFailure(.photoNotPrepared)
            case .unreadable:
                showPreparationFailure(.photoNotRead)
            }
        }
    }

    /// Pushes the Preview_Screen with the Upload_JPEG (3.6). Only the Preview_Screen keeps the bytes.
    private func showPreview(_ jpeg: Data) {
        guard let navigationController = navigationController else {
            return
        }
        let preview = PreviewViewController(jpeg: jpeg, dependencies: dependencies) { [weak self] in
            guard let self = self, let navigationController = self.navigationController else {
                return
            }
            navigationController.popToViewController(self, animated: true)
        }
        if navigationController.topViewController !== self {
            navigationController.popToViewController(self, animated: false)
        }
        navigationController.pushViewController(preview, animated: true)
    }

    private func setControlsEnabled(_ enabled: Bool) {
        chooseFromLibraryButton.isEnabled = enabled
        takePhotoButton.isEnabled = enabled
        settingsItem?.isEnabled = enabled
    }

    // MARK: - Messages

    private func showStatus(_ message: String) {
        retryStateView?.isHidden = true
        statusLabel.text = message
        statusLabel.isHidden = false
        UIAccessibility.post(notification: .layoutChanged, argument: statusLabel)
        scrollToVisible(statusLabel)
    }

    /// The 4.5 / 4.6 message with "Choose Again" and no Retry.
    private func showPreparationFailure(_ presentation: FailurePresentation) {
        statusLabel.text = nil
        statusLabel.isHidden = true

        let retryView: RetryStateView
        if let existing = retryStateView {
            retryView = existing
            retryView.configure(with: presentation)
        } else {
            retryView = RetryStateView(presentation: presentation)
            retryView.translatesAutoresizingMaskIntoConstraints = false
            retryView.onChooseAgain = { [weak self] in
                self?.chooseAgainAfterFailure()
            }
            retryStateView = retryView
            let stack = content.stackView
            let index = (stack.arrangedSubviews.firstIndex(of: statusLabel) ?? stack.arrangedSubviews.count - 1) + 1
            stack.insertArrangedSubview(retryView, at: index)
        }
        retryView.isHidden = false
        scrollToVisible(retryView)
    }

    /// Clears the failure and moves focus to "Choose from Library". The picker opens only on the
    /// user's next tap of "Choose from Library" or "Take Photo" (3.2, 3.3, 3.8).
    private func chooseAgainAfterFailure() {
        clearMessages()
        UIAccessibility.post(notification: .layoutChanged, argument: chooseFromLibraryButton)
        scrollToVisible(chooseFromLibraryButton)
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
