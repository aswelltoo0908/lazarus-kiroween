// The Result_Card for one validated Explain_Response, including the Unknown_Result.
// Requirements 7.11, 7.12, 7.13, 8.1–8.5, 11.1, 11.3, 11.4, 11.5, 11.6, 14.1, 14.2.
import UIKit
import LazarusKit

/// Shows a validated result, top to bottom, in a scrolling stack:
/// 1. "Test data" badge when `source` is `fixture` (8.2);
/// 2. the Risk_Banner when `risk` is non-null, above the title (8.3);
/// 3. the title, with the header accessibility trait;
/// 4. each `keyPoints` item, then each `sentences` item, in contract order (8.1);
/// 5. the read-only action summary (7.11) and clarification text (7.12), when present;
/// 6. "Read Aloud", which reads as "Stop Reading" while speech is playing (11.1, 11.3, 11.4);
/// 7. "Choose Another Photo" when `kind` is `unclear`, which includes the Unknown_Result (8.4, 8.5).
///
/// Actions are text only: there is no save, schedule, or confirm control, and this file uses
/// no Reminders or Calendar API (7.13). Speech starts only from a tap on "Read Aloud" (11.6)
/// and stops when the card leaves the screen (11.5).
final class ResultCardViewController: UIViewController {

    let response: ExplainResponse

    /// Called when the user taps "Choose Another Photo". The owner returns to the image picker.
    var onChooseAnotherPhoto: (() -> Void)?

    private let content = ScrollingStackView()
    private let speechReader = SpeechReader()
    private let readAloudButton = UIFactory.makeButton(title: Copy.readAloud, style: .primary)
    private let chooseAnotherPhotoButton = UIFactory.makeButton(title: Copy.chooseAnotherPhoto, style: .primary)

    init(response: ExplainResponse, onChooseAnotherPhoto: (() -> Void)? = nil) {
        self.response = response
        self.onChooseAnotherPhoto = onChooseAnotherPhoto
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

        speechReader.onStateChange = { [weak self] speaking in
            self?.updateReadAloudTitle(speaking: speaking)
        }
        readAloudButton.addTarget(self, action: #selector(readAloudTapped), for: .touchUpInside)
        chooseAnotherPhotoButton.addTarget(self, action: #selector(chooseAnotherPhotoTapped), for: .touchUpInside)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // Leaving the card stops speech (11.5).
        speechReader.stop()
    }

    // MARK: - Content

    private func buildContent() {
        if response.source == .fixture {
            content.addArranged(makeTestDataBadge())
        }

        if let risk = response.risk {
            content.addArranged(RiskBannerView(risk: risk))
        }

        let titleLabel = UIFactory.makeLabel(text: response.title, style: .title2)
        titleLabel.accessibilityTraits = .header
        content.addArranged(titleLabel)

        if !response.keyPoints.isEmpty {
            let points = makeGroup()
            for point in response.keyPoints {
                // The bullet is drawn by the app; the server text is shown as received.
                let label = UIFactory.makeLabel(text: "\u{2022} " + point, style: .body)
                label.accessibilityLabel = point
                points.addArrangedSubview(label)
            }
            content.addArranged(points)
        }

        if !response.sentences.isEmpty {
            let sentences = makeGroup()
            for sentence in response.sentences {
                sentences.addArrangedSubview(UIFactory.makeLabel(text: sentence, style: .body))
            }
            content.addArranged(sentences)
        }

        // Read-only text, no controls (7.11, 7.12, 7.13).
        if let action = response.action {
            content.addArranged(UIFactory.makeLabel(text: ResultPresentation.actionSummary(action),
                                                    style: .body))
        }
        if let clarification = response.needsClarification {
            content.addArranged(UIFactory.makeLabel(text: ResultPresentation.clarificationText(clarification),
                                                    style: .body))
        }

        content.addSpacer(8)

        let offersChooseAnotherPhoto = response.kind == .unclear
        if offersChooseAnotherPhoto {
            // Choosing another photo is the main next step for an unclear or Unknown result.
            chooseAnotherPhotoButton.style = .primary
            readAloudButton.style = .secondary
            content.addArranged(chooseAnotherPhotoButton)
            content.addArranged(readAloudButton)
        } else {
            readAloudButton.style = .primary
            content.addArranged(readAloudButton)
        }
    }

    /// A vertical group with tighter spacing than the page stack.
    private func makeGroup() -> UIStackView {
        let group = UIStackView()
        group.translatesAutoresizingMaskIntoConstraints = false
        group.axis = .vertical
        group.alignment = .fill
        group.distribution = .fill
        group.spacing = 8
        return group
    }

    /// The "Test data" badge, sized to its text and aligned to the leading edge (8.2).
    private func makeTestDataBadge() -> UIView {
        let badge = UIView()
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.backgroundColor = Palette.testDataBackground
        badge.layer.cornerRadius = 6.0
        badge.clipsToBounds = true

        let label = UIFactory.makeLabel(text: Copy.testDataLabel, style: .subheadline, color: Palette.testDataText)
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

    // MARK: - Read aloud (11.1–11.6)

    @objc private func readAloudTapped() {
        if speechReader.isSpeaking {
            speechReader.stop()
        } else {
            speechReader.speak(ResultPresentation.utterances(for: response))
        }
        updateReadAloudTitle(speaking: speechReader.isSpeaking)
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

    // MARK: - Choose Another Photo (8.4, 8.5)

    @objc private func chooseAnotherPhotoTapped() {
        speechReader.stop()
        onChooseAnotherPhoto?()
    }
}
