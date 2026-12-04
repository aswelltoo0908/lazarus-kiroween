import AVFoundation
import Photos
import UIKit
import LazarusKit

/// V6 4-Zone Unified Omnibar Screen for iOS 12.0 (`375x667` iPhone 6).
/// Matches `/demo` (`backend/src/demo-page.ts` + `backend/web/demo-client.js`) 1:1 visually
/// and routes all turns through `POST /v1/turn` while preserving privacy and native EventKit confirmation.
final class AssistantHubViewController: UIViewController,
                                        TabActivityStopping,
                                        UITextViewDelegate,
                                        UITextFieldDelegate,
                                        UIImagePickerControllerDelegate,
                                        UINavigationControllerDelegate {

    // MARK: - V6 Scene & Write Operation Models

    private enum SceneKind: Int, CaseIterable {
        case menu = 0
        case camera
        case calendar
        case remind
        case write
        case scam
        case ask

        var chipTitle: String {
            switch self {
            case .menu: return "\u{1F35C} Menu Q&A"
            case .camera: return "\u{1F4F7} Live Camera"
            case .calendar: return "\u{1F4C5} Add to Calendar"
            case .remind: return "\u{23F0} 8:00 AM/PM Guard"
            case .write: return "\u{2709}\u{FE0F} Polish / Translate"
            case .scam: return "\u{1F6E1}\u{FE0F} Scam SMS Shield"
            case .ask: return "\u{1F9E0} Ask Anything"
            }
        }

        var placeholder: String {
            switch self {
            case .menu: return "Ask about allergens, ingredients, or vegetarian dishes\u{2026}"
            case .camera: return "Ask about this photo\u{2026}"
            case .calendar: return "Put an event on my calendar\u{2026}"
            case .remind: return "Ask for a reminder, e.g. every day at 8\u{2026}"
            case .write: return "Paste or type text to polish or translate\u{2026}"
            case .scam: return "Attach a text screenshot or ask if a message looks suspicious\u{2026}"
            case .ask: return "Ask Lazarus\u{2026}"
            }
        }

        var sampleText: String? {
            switch self {
            case .menu: return "Which dish is vegetarian, and any wheat allergens?"
            case .camera: return nil
            case .calendar: return "Put team study session on my calendar tomorrow at 3 PM"
            case .remind: return "Remind me every day at 8"
            case .write: return "Need extension on assignment, sick yesterday"
            case .scam: return "Does this delivery message look suspicious?"
            case .ask: return "Explain why a 1 GB RAM phone crashes decoding large photos, in simple terms."
            }
        }

        var samplePresetKey: String? {
            switch self {
            case .menu: return "menu"
            case .scam: return "usps"
            default: return nil
            }
        }
    }

    private enum WriteOpKind: String, CaseIterable {
        case tone = "tone"
        case rewrite = "rewrite"
        case summarize = "summarize"
        case translate = "translate"

        var pillTitle: String {
            switch self {
            case .tone: return "More Polite"
            case .rewrite: return "Rewrite"
            case .summarize: return "Summarize"
            case .translate: return "Translate"
            }
        }
    }

    private struct AttachedPhoto {
        let jpeg: Data
        let image: UIImage
        let label: String
        let presetKey: String?
    }

    // MARK: - V6 Palette Constants

    private enum V6Color {
        static let canvas = Palette.rgb(0xFAF7F0)
        static let surface = Palette.rgb(0xFFFFFF)
        static let line = Palette.rgb(0xE6DFD3)
        static let ink = Palette.rgb(0x141417)
        static let muted = Palette.rgb(0x665B51)
        static let headerBadge = Palette.rgb(0x6A4A30)
        static let headerBtnInk = Palette.rgb(0x4D3728)
        static let chipInk = Palette.rgb(0x392E25)
        static let chipActiveFill = Palette.rgb(0xFFF3E0)
        static let chipActiveBorder = Palette.rgb(0xEA6A00)
        static let chipActiveInk = Palette.rgb(0x97400C)
        static let suggestionFill = Palette.rgb(0xFFF8ED)
        static let sendOrange = Palette.rgb(0xC2410C)
        static let recordingRed = Palette.rgb(0xDC2626)
        static let photoTrayFill = Palette.rgb(0xF1F5F9)
        static let writeTrayBorder = Palette.rgb(0xEBC69E)
        static let writeOptBorder = Palette.rgb(0xD8AD86)
        static let writeOptInk = Palette.rgb(0x783713)
        static let fixtureTagFill = Palette.rgb(0xFEF3C7)
        static let fixtureTagInk = Palette.rgb(0x92400E)
        static let confirmDashed = Palette.rgb(0x9A9186)
        static let keyPointInk = Palette.rgb(0x433D38)
    }

    private static let askFollowupTrigger = "Explain why a 1 GB RAM phone crashes decoding large photos, in simple terms."
    private static let askFollowupPrompt = "How does Lazarus avoid that?"

    // MARK: - Dependencies & Runtime State

    private let dependencies: AppDependencies
    private let turnService: TurnService
    private let speechListener: SpeechListening
    private let speechReader = SpeechReader()
    private let downscaler = ImageDownscaler()

    private var activeScene: SceneKind = .ask
    private var activeWriteOp: WriteOpKind = .tone
    private var attachedPhoto: AttachedPhoto?
    private var isPreparingPhoto = false
    private var isRequestInFlight = false
    private var requestGeneration = 0
    private var healthGeneration = 0
    private var conversationContextJSON: Data?

    private var dictationBasePrefix = ""
    private var lastInputWasDictated = false
    private weak var activeSpeakerButton: UIButton?
    private weak var activeActionChoiceContainer: UIStackView?
    private weak var failedBotCard: UIView?

    // MARK: - Zone 1 Views (Minimal Header)

    private let appHeader = UIView()
    private let mascotSprite = MascotCompanionView()
    private let headerTitleLabel = UILabel()
    private let modeBadgeLabel = UILabel()
    private let replayButton = UIButton(type: .system)
    private let newChatButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)

    // MARK: - Zone 2 Views (Scene Bar + Suggestion Strip)

    private let sceneBar = UIScrollView()
    private var sceneChipButtons: [(SceneKind, UIButton)] = []

    private let topBannersStack = UIStackView()
    private let sceneSuggestionBar = UIView()
    private let samplePromptLabel = UILabel()
    private let useSampleButton = UIButton(type: .system)
    private var pendingSuggestionUseClipboard = false

    // MARK: - Zone 3 Views (Chat Stream + Empty Hero)

    private let chatContainer = UIView()
    private let emptyHero = UIView()
    private let chatScroll = UIScrollView()
    private let messagesStack = UIStackView()

    // MARK: - Zone 4 Views (Omnibar Composer)

    private let omnibarWrap = UIView()
    private var omnibarBottomConstraint: NSLayoutConstraint?

    private let photoTray = UIView()
    private let trayThumb = UIImageView()
    private let trayLabel = UILabel()

    private let writeTray = UIView()
    private var writeOpButtons: [(WriteOpKind, UIButton)] = []
    private let targetLanguageField = UITextField()
    private let composeStatusLabel = UILabel()

    private let attachButton = UIButton(type: .system)
    private let omniInput = UITextView()
    private let omniPlaceholder = UILabel()
    private var omniInputHeightConstraint: NSLayoutConstraint?
    private let micButton = UIButton(type: .system)
    private let sendButton = UIButton(type: .system)

    // MARK: - Init

    init(dependencies: AppDependencies,
         turnService: TurnService,
         speechListener: SpeechListening = SpeechListener()) {
        self.dependencies = dependencies
        self.turnService = turnService
        self.speechListener = speechListener
        super.init(nibName: nil, bundle: nil)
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
        view.backgroundColor = V6Color.canvas

        buildLayout()
        wireSpeechCallbacks()
        wireKeyboardNotifications()
        selectScene(.ask, openPanel: false)
        syncOmnibarUI()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        refreshModeBadgeFromHealth()
        updateSceneSuggestionVisibility()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopActivity()
    }

    func stopActivity() {
        if speechListener.isActive {
            speechListener.cancel()
        }
        stopReadingAloud()
        updateMicButtonUI()
        if !isRequestInFlight {
            mascotSprite.setState(.idle)
        }
    }

    func activateFromShortcut(startVoice: Bool) {
        loadViewIfNeeded()
        if startVoice {
            if !speechListener.isActive {
                startDictation()
            }
        } else {
            omniInput.becomeFirstResponder()
        }
    }

    // MARK: - Layout Construction

    private func buildLayout() {
        let guide = view.safeAreaLayoutGuide

        buildZone1Header()
        buildZone2SceneBar()
        buildZone3ChatStream()
        buildZone4Omnibar()

        view.addSubview(appHeader)
        view.addSubview(sceneBar)
        view.addSubview(topBannersStack)
        view.addSubview(chatContainer)
        view.addSubview(omnibarWrap)

        let bottomConstraint = omnibarWrap.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
        self.omnibarBottomConstraint = bottomConstraint

        NSLayoutConstraint.activate([
            appHeader.topAnchor.constraint(equalTo: guide.topAnchor),
            appHeader.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            appHeader.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            appHeader.heightAnchor.constraint(equalToConstant: 52),

            sceneBar.topAnchor.constraint(equalTo: appHeader.bottomAnchor),
            sceneBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sceneBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sceneBar.heightAnchor.constraint(equalToConstant: 44),

            topBannersStack.topAnchor.constraint(equalTo: sceneBar.bottomAnchor),
            topBannersStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBannersStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            chatContainer.topAnchor.constraint(equalTo: topBannersStack.bottomAnchor),
            chatContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            chatContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chatContainer.bottomAnchor.constraint(equalTo: omnibarWrap.topAnchor),

            omnibarWrap.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            omnibarWrap.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomConstraint
        ])
    }

    private func buildZone1Header() {
        appHeader.translatesAutoresizingMaskIntoConstraints = false
        appHeader.backgroundColor = V6Color.canvas

        let bottomLine = makeHairline()
        appHeader.addSubview(bottomLine)

        headerTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerTitleLabel.text = "Ask Lazarus"
        headerTitleLabel.font = UIFont.systemFont(ofSize: 15.5, weight: .bold)
        headerTitleLabel.textColor = V6Color.ink
        headerTitleLabel.numberOfLines = 1
        headerTitleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        modeBadgeLabel.translatesAutoresizingMaskIntoConstraints = false
        modeBadgeLabel.text = "Checking\u{2026}"
        modeBadgeLabel.font = UIFont.systemFont(ofSize: 10.5, weight: .bold)
        modeBadgeLabel.textColor = V6Color.headerBadge
        modeBadgeLabel.numberOfLines = 1
        modeBadgeLabel.lineBreakMode = .byTruncatingTail
        modeBadgeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let titleStack = UIStackView(arrangedSubviews: [headerTitleLabel, modeBadgeLabel])
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        titleStack.axis = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 1

        styleHeaderControlButton(replayButton, title: "\u{21BB}", width: 32, fontSize: 14)
        replayButton.accessibilityLabel = "Replay Intro"
        replayButton.addTarget(self, action: #selector(replayIntroTapped), for: .touchUpInside)

        styleHeaderControlButton(newChatButton, title: "New", width: 44, fontSize: 11.5)
        newChatButton.accessibilityLabel = "New Chat"
        newChatButton.addTarget(self, action: #selector(newChatTapped), for: .touchUpInside)

        styleHeaderControlButton(settingsButton, title: "\u{2699}", width: 32, fontSize: 14)
        settingsButton.accessibilityLabel = "Settings"
        settingsButton.addTarget(self, action: #selector(settingsButtonTapped), for: .touchUpInside)

        let controlsStack = UIStackView(arrangedSubviews: [replayButton, newChatButton, settingsButton])
        controlsStack.translatesAutoresizingMaskIntoConstraints = false
        controlsStack.axis = .horizontal
        controlsStack.alignment = .center
        controlsStack.spacing = 5
        controlsStack.setContentCompressionResistancePriority(.required, for: .horizontal)

        appHeader.addSubview(mascotSprite)
        appHeader.addSubview(titleStack)
        appHeader.addSubview(controlsStack)

        NSLayoutConstraint.activate([
            mascotSprite.leadingAnchor.constraint(equalTo: appHeader.leadingAnchor, constant: 12),
            mascotSprite.centerYAnchor.constraint(equalTo: appHeader.centerYAnchor),

            titleStack.leadingAnchor.constraint(equalTo: mascotSprite.trailingAnchor, constant: 8),
            titleStack.centerYAnchor.constraint(equalTo: appHeader.centerYAnchor),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: controlsStack.leadingAnchor, constant: -8),

            controlsStack.trailingAnchor.constraint(equalTo: appHeader.trailingAnchor, constant: -10),
            controlsStack.centerYAnchor.constraint(equalTo: appHeader.centerYAnchor),

            bottomLine.leadingAnchor.constraint(equalTo: appHeader.leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: appHeader.trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: appHeader.bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    private func styleHeaderControlButton(_ button: UIButton, title: String, width: CGFloat, fontSize: CGFloat) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(title, for: .normal)
        button.setTitleColor(V6Color.headerBtnInk, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: fontSize, weight: .bold)
        button.backgroundColor = V6Color.surface
        button.layer.cornerRadius = 8
        button.layer.borderWidth = 1
        button.layer.borderColor = V6Color.line.cgColor
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: width),
            button.heightAnchor.constraint(equalToConstant: 30)
        ])
    }

    private func buildZone2SceneBar() {
        sceneBar.translatesAutoresizingMaskIntoConstraints = false
        sceneBar.backgroundColor = V6Color.surface
        sceneBar.showsHorizontalScrollIndicator = false
        sceneBar.alwaysBounceHorizontal = true

        let chipsRow = UIStackView()
        chipsRow.translatesAutoresizingMaskIntoConstraints = false
        chipsRow.axis = .horizontal
        chipsRow.alignment = .center
        chipsRow.spacing = 6

        for kind in SceneKind.allCases {
            let chip = UIButton(type: .system)
            chip.translatesAutoresizingMaskIntoConstraints = false
            chip.tag = kind.rawValue
            chip.setTitle(kind.chipTitle, for: .normal)
            chip.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
            chip.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            chip.layer.cornerRadius = 15
            chip.layer.borderWidth = 1
            chip.heightAnchor.constraint(equalToConstant: 30).isActive = true
            chip.setContentCompressionResistancePriority(.required, for: .horizontal)
            chip.addTarget(self, action: #selector(sceneChipTapped(_:)), for: .touchUpInside)
            sceneChipButtons.append((kind, chip))
            chipsRow.addArrangedSubview(chip)
        }

        sceneBar.addSubview(chipsRow)

        let sceneBottomLine = UIView()
        sceneBottomLine.translatesAutoresizingMaskIntoConstraints = false
        sceneBottomLine.backgroundColor = V6Color.line
        sceneBar.addSubview(sceneBottomLine)

        NSLayoutConstraint.activate([
            chipsRow.leadingAnchor.constraint(equalTo: sceneBar.contentLayoutGuide.leadingAnchor, constant: 10),
            chipsRow.trailingAnchor.constraint(equalTo: sceneBar.contentLayoutGuide.trailingAnchor, constant: -10),
            chipsRow.topAnchor.constraint(equalTo: sceneBar.contentLayoutGuide.topAnchor),
            chipsRow.bottomAnchor.constraint(equalTo: sceneBar.contentLayoutGuide.bottomAnchor),
            chipsRow.heightAnchor.constraint(equalTo: sceneBar.frameLayoutGuide.heightAnchor),

            sceneBottomLine.leadingAnchor.constraint(equalTo: sceneBar.frameLayoutGuide.leadingAnchor),
            sceneBottomLine.trailingAnchor.constraint(equalTo: sceneBar.frameLayoutGuide.trailingAnchor),
            sceneBottomLine.bottomAnchor.constraint(equalTo: sceneBar.frameLayoutGuide.bottomAnchor),
            sceneBottomLine.heightAnchor.constraint(equalToConstant: 1)
        ])

        // Collapsible scene suggestion bar
        topBannersStack.translatesAutoresizingMaskIntoConstraints = false
        topBannersStack.axis = .vertical
        topBannersStack.alignment = .fill

        sceneSuggestionBar.translatesAutoresizingMaskIntoConstraints = false
        sceneSuggestionBar.backgroundColor = V6Color.suggestionFill
        sceneSuggestionBar.isHidden = true

        samplePromptLabel.translatesAutoresizingMaskIntoConstraints = false
        samplePromptLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        samplePromptLabel.textColor = V6Color.keyPointInk
        samplePromptLabel.numberOfLines = 2
        samplePromptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        useSampleButton.translatesAutoresizingMaskIntoConstraints = false
        useSampleButton.setTitle("Use sample", for: .normal)
        useSampleButton.setTitleColor(V6Color.ink, for: .normal)
        useSampleButton.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        useSampleButton.backgroundColor = V6Color.line
        useSampleButton.layer.cornerRadius = 7
        useSampleButton.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
        useSampleButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        useSampleButton.setContentHuggingPriority(.required, for: .horizontal)
        useSampleButton.addTarget(self, action: #selector(useSceneSampleTapped), for: .touchUpInside)

        let suggestionLine = makeHairline()
        sceneSuggestionBar.addSubview(samplePromptLabel)
        sceneSuggestionBar.addSubview(useSampleButton)
        sceneSuggestionBar.addSubview(suggestionLine)

        NSLayoutConstraint.activate([
            samplePromptLabel.leadingAnchor.constraint(equalTo: sceneSuggestionBar.leadingAnchor, constant: 10),
            samplePromptLabel.topAnchor.constraint(equalTo: sceneSuggestionBar.topAnchor, constant: 6),
            samplePromptLabel.bottomAnchor.constraint(equalTo: sceneSuggestionBar.bottomAnchor, constant: -6),

            useSampleButton.leadingAnchor.constraint(equalTo: samplePromptLabel.trailingAnchor, constant: 8),
            useSampleButton.trailingAnchor.constraint(equalTo: sceneSuggestionBar.trailingAnchor, constant: -10),
            useSampleButton.centerYAnchor.constraint(equalTo: sceneSuggestionBar.centerYAnchor),

            suggestionLine.leadingAnchor.constraint(equalTo: sceneSuggestionBar.leadingAnchor),
            suggestionLine.trailingAnchor.constraint(equalTo: sceneSuggestionBar.trailingAnchor),
            suggestionLine.bottomAnchor.constraint(equalTo: sceneSuggestionBar.bottomAnchor),
            suggestionLine.heightAnchor.constraint(equalToConstant: 1)
        ])

        topBannersStack.addArrangedSubview(sceneSuggestionBar)
    }

    private func buildZone3ChatStream() {
        chatContainer.translatesAutoresizingMaskIntoConstraints = false
        chatContainer.backgroundColor = V6Color.canvas

        let tapDismiss = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped))
        tapDismiss.cancelsTouchesInView = false
        chatContainer.addGestureRecognizer(tapDismiss)

        // Centered Empty Hero (`empty-hero`)
        emptyHero.translatesAutoresizingMaskIntoConstraints = false

        let heroHeading = UILabel()
        heroHeading.translatesAutoresizingMaskIntoConstraints = false
        heroHeading.text = "What would you like to ask?"
        heroHeading.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        heroHeading.textColor = V6Color.ink
        heroHeading.textAlignment = .center
        heroHeading.numberOfLines = 0

        let heroSub = UILabel()
        heroSub.translatesAutoresizingMaskIntoConstraints = false
        heroSub.text = "Type, speak, or add a photo. You can follow up on any reply."
        heroSub.font = UIFont.systemFont(ofSize: 12.5, weight: .regular)
        heroSub.textColor = V6Color.muted
        heroSub.textAlignment = .center
        heroSub.numberOfLines = 0

        let lectureCard = makeQuickCard(
            title: "Try a lecture sheet",
            subtitle: "Ask what to submit",
            action: #selector(quickLectureTapped)
        )
        let billCard = makeQuickCard(
            title: "Try a utility bill",
            subtitle: "Ask when payment is due",
            action: #selector(quickBillTapped)
        )

        let quickGrid = UIStackView(arrangedSubviews: [lectureCard, billCard])
        quickGrid.translatesAutoresizingMaskIntoConstraints = false
        quickGrid.axis = .horizontal
        quickGrid.distribution = .fillEqually
        quickGrid.spacing = 8

        let heroStack = UIStackView(arrangedSubviews: [heroHeading, heroSub, quickGrid])
        heroStack.translatesAutoresizingMaskIntoConstraints = false
        heroStack.axis = .vertical
        heroStack.alignment = .fill
        heroStack.spacing = 6
        heroStack.setCustomSpacing(12, after: heroSub)
        emptyHero.addSubview(heroStack)

        // Scrollable conversation stream (`chat-stream`)
        chatScroll.translatesAutoresizingMaskIntoConstraints = false
        chatScroll.backgroundColor = .clear
        chatScroll.keyboardDismissMode = .interactive
        chatScroll.alwaysBounceVertical = true
        chatScroll.isHidden = true

        messagesStack.translatesAutoresizingMaskIntoConstraints = false
        messagesStack.axis = .vertical
        messagesStack.alignment = .fill
        messagesStack.spacing = 10
        chatScroll.addSubview(messagesStack)

        chatContainer.addSubview(emptyHero)
        chatContainer.addSubview(chatScroll)

        NSLayoutConstraint.activate([
            heroStack.topAnchor.constraint(equalTo: emptyHero.topAnchor),
            heroStack.bottomAnchor.constraint(equalTo: emptyHero.bottomAnchor),
            heroStack.leadingAnchor.constraint(equalTo: emptyHero.leadingAnchor),
            heroStack.trailingAnchor.constraint(equalTo: emptyHero.trailingAnchor),

            emptyHero.leadingAnchor.constraint(equalTo: chatContainer.leadingAnchor, constant: 16),
            emptyHero.trailingAnchor.constraint(equalTo: chatContainer.trailingAnchor, constant: -16),
            emptyHero.centerYAnchor.constraint(equalTo: chatContainer.centerYAnchor),
            emptyHero.topAnchor.constraint(greaterThanOrEqualTo: chatContainer.topAnchor, constant: 8),
            emptyHero.bottomAnchor.constraint(lessThanOrEqualTo: chatContainer.bottomAnchor, constant: -8),

            chatScroll.topAnchor.constraint(equalTo: chatContainer.topAnchor),
            chatScroll.bottomAnchor.constraint(equalTo: chatContainer.bottomAnchor),
            chatScroll.leadingAnchor.constraint(equalTo: chatContainer.leadingAnchor),
            chatScroll.trailingAnchor.constraint(equalTo: chatContainer.trailingAnchor),

            messagesStack.topAnchor.constraint(equalTo: chatScroll.contentLayoutGuide.topAnchor, constant: 12),
            messagesStack.bottomAnchor.constraint(equalTo: chatScroll.contentLayoutGuide.bottomAnchor, constant: -12),
            messagesStack.leadingAnchor.constraint(equalTo: chatScroll.contentLayoutGuide.leadingAnchor, constant: 12),
            messagesStack.trailingAnchor.constraint(equalTo: chatScroll.contentLayoutGuide.trailingAnchor, constant: -12),
            messagesStack.widthAnchor.constraint(equalTo: chatScroll.frameLayoutGuide.widthAnchor, constant: -24)
        ])
    }

    private func makeQuickCard(title: String, subtitle: String, action: Selector) -> UIControl {
        let card = UIControl()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = V6Color.surface
        card.layer.cornerRadius = 10
        card.layer.borderWidth = 1
        card.layer.borderColor = V6Color.line.cgColor
        card.isAccessibilityElement = true
        card.accessibilityTraits = .button
        card.accessibilityLabel = title + ". " + subtitle
        card.addTarget(self, action: action, for: .touchUpInside)

        let titleLbl = UILabel()
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.text = title
        titleLbl.font = UIFont.systemFont(ofSize: 12.5, weight: .bold)
        titleLbl.textColor = V6Color.ink
        titleLbl.numberOfLines = 2
        titleLbl.isUserInteractionEnabled = false

        let subLbl = UILabel()
        subLbl.translatesAutoresizingMaskIntoConstraints = false
        subLbl.text = subtitle
        subLbl.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        subLbl.textColor = V6Color.muted
        subLbl.numberOfLines = 2
        subLbl.isUserInteractionEnabled = false

        let stack = UIStackView(arrangedSubviews: [titleLbl, subLbl])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 2
        stack.isUserInteractionEnabled = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10)
        ])
        return card
    }

    private func buildZone4Omnibar() {
        omnibarWrap.translatesAutoresizingMaskIntoConstraints = false
        omnibarWrap.backgroundColor = V6Color.surface

        let topLine = makeHairline()
        omnibarWrap.addSubview(topLine)

        // Photo Tray (`photoTray`)
        photoTray.translatesAutoresizingMaskIntoConstraints = false
        photoTray.backgroundColor = V6Color.photoTrayFill
        photoTray.layer.cornerRadius = 9
        photoTray.layer.borderWidth = 1
        photoTray.layer.borderColor = V6Color.line.cgColor
        photoTray.isHidden = true

        trayThumb.translatesAutoresizingMaskIntoConstraints = false
        trayThumb.contentMode = .scaleAspectFill
        trayThumb.clipsToBounds = true
        trayThumb.layer.cornerRadius = 6

        trayLabel.translatesAutoresizingMaskIntoConstraints = false
        trayLabel.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        trayLabel.textColor = V6Color.ink
        trayLabel.numberOfLines = 1
        trayLabel.lineBreakMode = .byTruncatingTail

        let traySub = UILabel()
        traySub.translatesAutoresizingMaskIntoConstraints = false
        traySub.text = "Uploads only when you tap Send"
        traySub.font = UIFont.systemFont(ofSize: 10.5, weight: .regular)
        traySub.textColor = V6Color.muted
        traySub.numberOfLines = 1

        let trayMeta = UIStackView(arrangedSubviews: [trayLabel, traySub])
        trayMeta.translatesAutoresizingMaskIntoConstraints = false
        trayMeta.axis = .vertical
        trayMeta.spacing = 1

        let removePhotoBtn = makeRoundCloseButton(action: #selector(removePhotoTapped), accessibilityLabel: "Remove photo")
        photoTray.addSubview(trayThumb)
        photoTray.addSubview(trayMeta)
        photoTray.addSubview(removePhotoBtn)

        NSLayoutConstraint.activate([
            trayThumb.leadingAnchor.constraint(equalTo: photoTray.leadingAnchor, constant: 8),
            trayThumb.topAnchor.constraint(equalTo: photoTray.topAnchor, constant: 7),
            trayThumb.bottomAnchor.constraint(equalTo: photoTray.bottomAnchor, constant: -7),
            trayThumb.widthAnchor.constraint(equalToConstant: 38),
            trayThumb.heightAnchor.constraint(equalToConstant: 38),

            trayMeta.leadingAnchor.constraint(equalTo: trayThumb.trailingAnchor, constant: 8),
            trayMeta.centerYAnchor.constraint(equalTo: photoTray.centerYAnchor),
            trayMeta.trailingAnchor.constraint(lessThanOrEqualTo: removePhotoBtn.leadingAnchor, constant: -8),

            removePhotoBtn.trailingAnchor.constraint(equalTo: photoTray.trailingAnchor, constant: -8),
            removePhotoBtn.centerYAnchor.constraint(equalTo: photoTray.centerYAnchor)
        ])

        // Write Tray (`writeTray`)
        writeTray.translatesAutoresizingMaskIntoConstraints = false
        writeTray.backgroundColor = V6Color.chipActiveFill
        writeTray.layer.cornerRadius = 9
        writeTray.layer.borderWidth = 1
        writeTray.layer.borderColor = V6Color.writeTrayBorder.cgColor
        writeTray.isHidden = true

        let writeScroll = UIScrollView()
        writeScroll.translatesAutoresizingMaskIntoConstraints = false
        writeScroll.showsHorizontalScrollIndicator = false

        let writePillsStack = UIStackView()
        writePillsStack.translatesAutoresizingMaskIntoConstraints = false
        writePillsStack.axis = .horizontal
        writePillsStack.alignment = .center
        writePillsStack.spacing = 5

        for (idx, op) in WriteOpKind.allCases.enumerated() {
            let btn = UIButton(type: .system)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.tag = idx
            btn.setTitle(op.pillTitle, for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .bold)
            btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
            btn.layer.cornerRadius = 12
            btn.layer.borderWidth = 1
            btn.heightAnchor.constraint(equalToConstant: 25).isActive = true
            btn.setContentCompressionResistancePriority(.required, for: .horizontal)
            btn.addTarget(self, action: #selector(writeOpTapped(_:)), for: .touchUpInside)
            writeOpButtons.append((op, btn))
            writePillsStack.addArrangedSubview(btn)
        }
        writeScroll.addSubview(writePillsStack)

        let exitWriteBtn = makeRoundCloseButton(action: #selector(exitWriteTapped), accessibilityLabel: "Exit writing mode")
        writeTray.addSubview(writeScroll)
        writeTray.addSubview(exitWriteBtn)

        NSLayoutConstraint.activate([
            writeTray.heightAnchor.constraint(equalToConstant: 37),

            writeScroll.leadingAnchor.constraint(equalTo: writeTray.leadingAnchor, constant: 7),
            writeScroll.topAnchor.constraint(equalTo: writeTray.topAnchor),
            writeScroll.bottomAnchor.constraint(equalTo: writeTray.bottomAnchor),
            writeScroll.trailingAnchor.constraint(equalTo: exitWriteBtn.leadingAnchor, constant: -6),

            writePillsStack.leadingAnchor.constraint(equalTo: writeScroll.contentLayoutGuide.leadingAnchor),
            writePillsStack.trailingAnchor.constraint(equalTo: writeScroll.contentLayoutGuide.trailingAnchor),
            writePillsStack.topAnchor.constraint(equalTo: writeScroll.contentLayoutGuide.topAnchor),
            writePillsStack.bottomAnchor.constraint(equalTo: writeScroll.contentLayoutGuide.bottomAnchor),
            writePillsStack.heightAnchor.constraint(equalTo: writeScroll.frameLayoutGuide.heightAnchor),

            exitWriteBtn.trailingAnchor.constraint(equalTo: writeTray.trailingAnchor, constant: -7),
            exitWriteBtn.centerYAnchor.constraint(equalTo: writeTray.centerYAnchor)
        ])

        // Target language field (`targetLanguage`)
        targetLanguageField.translatesAutoresizingMaskIntoConstraints = false
        targetLanguageField.placeholder = "Target language, e.g. French"
        targetLanguageField.font = UIFont.systemFont(ofSize: 13)
        targetLanguageField.textColor = V6Color.ink
        targetLanguageField.backgroundColor = V6Color.surface
        targetLanguageField.layer.cornerRadius = 8
        targetLanguageField.layer.borderWidth = 1
        targetLanguageField.layer.borderColor = V6Color.line.cgColor
        targetLanguageField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 9, height: 1))
        targetLanguageField.leftViewMode = .always
        targetLanguageField.returnKeyType = .done
        targetLanguageField.delegate = self
        targetLanguageField.heightAnchor.constraint(equalToConstant: 34).isActive = true
        targetLanguageField.isHidden = true

        // Status line (`composeStatus`)
        composeStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        composeStatusLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .medium)
        composeStatusLabel.textColor = V6Color.muted
        composeStatusLabel.numberOfLines = 2
        composeStatusLabel.isHidden = true

        // Composer Row (`[📷 44] [omniInput flex] [🎤 44] [➤ 44]`)
        let composerRow = UIView()
        composerRow.translatesAutoresizingMaskIntoConstraints = false

        styleSquareComposerButton(attachButton, title: "\u{1F4F7}", filled: false)
        attachButton.accessibilityLabel = "Attach a photo"
        attachButton.addTarget(self, action: #selector(attachButtonTapped), for: .touchUpInside)

        omniInput.translatesAutoresizingMaskIntoConstraints = false
        omniInput.delegate = self
        omniInput.font = UIFont.systemFont(ofSize: 16)
        omniInput.textColor = V6Color.ink
        omniInput.backgroundColor = V6Color.surface
        omniInput.layer.cornerRadius = 10
        omniInput.layer.borderWidth = 1
        omniInput.layer.borderColor = V6Color.line.cgColor
        omniInput.textContainerInset = UIEdgeInsets(top: 11, left: 6, bottom: 11, right: 6)
        omniInput.isScrollEnabled = false
        omniInput.accessibilityLabel = "Message"

        omniPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        omniPlaceholder.text = "Ask Lazarus\u{2026}"
        omniPlaceholder.font = UIFont.systemFont(ofSize: 15)
        omniPlaceholder.textColor = V6Color.muted
        omniPlaceholder.numberOfLines = 1
        omniPlaceholder.lineBreakMode = .byTruncatingTail
        omniPlaceholder.isUserInteractionEnabled = false
        omniInput.addSubview(omniPlaceholder)

        styleSquareComposerButton(micButton, title: "\u{1F3A4}", filled: false)
        micButton.accessibilityLabel = "Dictate message"
        micButton.addTarget(self, action: #selector(micButtonTapped), for: .touchUpInside)

        styleSquareComposerButton(sendButton, title: "\u{27A4}", filled: true)
        sendButton.accessibilityLabel = "Send"
        sendButton.addTarget(self, action: #selector(sendButtonTapped), for: .touchUpInside)

        composerRow.addSubview(attachButton)
        composerRow.addSubview(omniInput)
        composerRow.addSubview(micButton)
        composerRow.addSubview(sendButton)

        let inputHeight = omniInput.heightAnchor.constraint(equalToConstant: 44)
        self.omniInputHeightConstraint = inputHeight

        NSLayoutConstraint.activate([
            attachButton.leadingAnchor.constraint(equalTo: composerRow.leadingAnchor),
            attachButton.bottomAnchor.constraint(equalTo: composerRow.bottomAnchor),
            attachButton.widthAnchor.constraint(equalToConstant: 44),
            attachButton.heightAnchor.constraint(equalToConstant: 44),

            omniInput.leadingAnchor.constraint(equalTo: attachButton.trailingAnchor, constant: 6),
            omniInput.trailingAnchor.constraint(equalTo: micButton.leadingAnchor, constant: -6),
            omniInput.topAnchor.constraint(equalTo: composerRow.topAnchor),
            omniInput.bottomAnchor.constraint(equalTo: composerRow.bottomAnchor),
            inputHeight,

            omniPlaceholder.leadingAnchor.constraint(equalTo: omniInput.leadingAnchor, constant: 11),
            omniPlaceholder.trailingAnchor.constraint(lessThanOrEqualTo: omniInput.trailingAnchor, constant: -10),
            omniPlaceholder.centerYAnchor.constraint(equalTo: omniInput.centerYAnchor),

            micButton.trailingAnchor.constraint(equalTo: sendButton.leadingAnchor, constant: -6),
            micButton.bottomAnchor.constraint(equalTo: composerRow.bottomAnchor),
            micButton.widthAnchor.constraint(equalToConstant: 44),
            micButton.heightAnchor.constraint(equalToConstant: 44),

            sendButton.trailingAnchor.constraint(equalTo: composerRow.trailingAnchor),
            sendButton.bottomAnchor.constraint(equalTo: composerRow.bottomAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 44),
            sendButton.heightAnchor.constraint(equalToConstant: 44)
        ])

        let omnibarStack = UIStackView(arrangedSubviews: [
            photoTray,
            writeTray,
            targetLanguageField,
            composeStatusLabel,
            composerRow
        ])
        omnibarStack.translatesAutoresizingMaskIntoConstraints = false
        omnibarStack.axis = .vertical
        omnibarStack.alignment = .fill
        omnibarStack.spacing = 7
        omnibarWrap.addSubview(omnibarStack)

        NSLayoutConstraint.activate([
            topLine.topAnchor.constraint(equalTo: omnibarWrap.topAnchor),
            topLine.leadingAnchor.constraint(equalTo: omnibarWrap.leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: omnibarWrap.trailingAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 1),

            omnibarStack.topAnchor.constraint(equalTo: omnibarWrap.topAnchor, constant: 7),
            omnibarStack.bottomAnchor.constraint(equalTo: omnibarWrap.bottomAnchor, constant: -9),
            omnibarStack.leadingAnchor.constraint(equalTo: omnibarWrap.leadingAnchor, constant: 8),
            omnibarStack.trailingAnchor.constraint(equalTo: omnibarWrap.trailingAnchor, constant: -8)
        ])

        refreshWriteOpButtons()
    }

    private func styleSquareComposerButton(_ button: UIButton, title: String, filled: Bool) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(title, for: .normal)
        button.layer.cornerRadius = 10
        if filled {
            button.backgroundColor = V6Color.sendOrange
            button.setTitleColor(V6Color.surface, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        } else {
            button.backgroundColor = V6Color.canvas
            button.setTitleColor(V6Color.ink, for: .normal)
            button.layer.borderWidth = 1
            button.layer.borderColor = V6Color.line.cgColor
            button.titleLabel?.font = UIFont.systemFont(ofSize: 17)
        }
    }

    private func makeRoundCloseButton(action: Selector, accessibilityLabel: String) -> UIButton {
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle("\u{00D7}", for: .normal)
        btn.setTitleColor(V6Color.ink, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        btn.backgroundColor = V6Color.line
        btn.layer.cornerRadius = 12
        btn.accessibilityLabel = accessibilityLabel
        btn.addTarget(self, action: action, for: .touchUpInside)
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 24),
            btn.heightAnchor.constraint(equalToConstant: 24)
        ])
        return btn
    }

    private func makeHairline() -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = V6Color.line
        return v
    }

    // MARK: - Health & Header Controls

    private func refreshModeBadgeFromHealth() {
        let settings = dependencies.settings
        guard settings.mode == .live, let url = settings.backendURL else {
            modeBadgeLabel.text = "Test data"
            return
        }
        healthGeneration += 1
        let gen = healthGeneration
        dependencies.apiClient.health(baseURL: url) { [weak self] status in
            guard let self = self, self.healthGeneration == gen else { return }
            switch status.state {
            case .ok:
                self.modeBadgeLabel.text = "Ready \u{00B7} Ask, snap, or paste"
            case .degraded:
                self.modeBadgeLabel.text = "Degraded"
            case .unusable:
                self.modeBadgeLabel.text = "Offline"
            }
        }
    }

    @objc private func replayIntroTapped() {
        omniInput.resignFirstResponder()
        if let window = view.window {
            SplashIntroView.play(over: window)
        } else {
            SplashIntroView.play(over: view)
        }
    }

    @objc private func settingsButtonTapped() {
        omniInput.resignFirstResponder()
        targetLanguageField.resignFirstResponder()
        tabBarController?.selectedIndex = 3
    }

    @objc private func newChatTapped() {
        requestGeneration += 1
        isRequestInFlight = false
        conversationContextJSON = nil
        activeActionChoiceContainer = nil
        lastInputWasDictated = false
        clearFailedBotCard()
        stopActivity()

        for sub in messagesStack.arrangedSubviews {
            messagesStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        chatScroll.isHidden = true
        emptyHero.isHidden = false

        omniInput.text = ""
        targetLanguageField.text = ""
        activeWriteOp = .tone
        refreshWriteOpButtons()
        setAttachedPhoto(nil)
        setComposeStatus(nil)
        selectScene(.ask, openPanel: false)
        recalculateInputHeight()
        syncOmnibarUI()
    }

    // MARK: - Scene Chips & Quick Presets

    @objc private func sceneChipTapped(_ sender: UIButton) {
        guard !isRequestInFlight, let kind = SceneKind(rawValue: sender.tag) else { return }
        selectScene(kind, openPanel: true)
    }

    private func selectScene(_ kind: SceneKind, openPanel: Bool) {
        activeScene = kind
        for (chipKind, btn) in sceneChipButtons {
            let selected = (chipKind == kind)
            btn.backgroundColor = selected ? V6Color.chipActiveFill : V6Color.canvas
            btn.layer.borderColor = (selected ? V6Color.chipActiveBorder : V6Color.line).cgColor
            btn.setTitleColor(selected ? V6Color.chipActiveInk : V6Color.chipInk, for: .normal)
        }

        omniPlaceholder.text = kind.placeholder
        let inWrite = (kind == .write)
        writeTray.isHidden = !inWrite
        targetLanguageField.isHidden = !(inWrite && activeWriteOp == .translate)

        updateSceneSuggestionVisibility()

        if openPanel && kind == .camera {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                presentImagePicker(sourceType: .camera)
            } else {
                presentImagePicker(sourceType: .photoLibrary)
            }
        }
    }

    private func updateSceneSuggestionVisibility() {
        let hasText = !omniInput.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasPhoto = (attachedPhoto != nil)
        guard !hasText && !hasPhoto && !isRequestInFlight else {
            sceneSuggestionBar.isHidden = true
            return
        }

        if activeScene == .write,
           UIPasteboard.general.hasStrings,
           let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty {
            pendingSuggestionUseClipboard = true
            let preview = clip.count > 48 ? String(clip.prefix(48)) + "\u{2026}" : clip
            samplePromptLabel.text = "Clipboard: \u{201C}" + preview + "\u{201D}"
            useSampleButton.setTitle("Paste text", for: .normal)
            sceneSuggestionBar.isHidden = false
            return
        }

        pendingSuggestionUseClipboard = false
        guard let sample = activeScene.sampleText else {
            sceneSuggestionBar.isHidden = true
            return
        }
        samplePromptLabel.text = sample
        useSampleButton.setTitle("Use sample", for: .normal)
        sceneSuggestionBar.isHidden = false
    }

    @objc private func useSceneSampleTapped() {
        guard !isRequestInFlight else { return }
        if pendingSuggestionUseClipboard,
           let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !clip.isEmpty {
            omniInput.text = ClippedText.clip(clip, limit: 4000)
            lastInputWasDictated = false
            textViewDidChange(omniInput)
            omniInput.becomeFirstResponder()
            return
        }

        if let sample = activeScene.sampleText {
            omniInput.text = sample
            lastInputWasDictated = false
            textViewDidChange(omniInput)
        }
        if let presetKey = activeScene.samplePresetKey {
            loadBundledPreset(presetKey, autoFillDefaultPrompt: false)
        }
    }

    @objc private func quickLectureTapped() {
        guard !isRequestInFlight else { return }
        loadBundledPreset("lecture", autoFillDefaultPrompt: true)
    }

    @objc private func quickBillTapped() {
        guard !isRequestInFlight else { return }
        loadBundledPreset("bill", autoFillDefaultPrompt: true)
    }

    // MARK: - Write Tray Controls

    @objc private func writeOpTapped(_ sender: UIButton) {
        let all = WriteOpKind.allCases
        guard sender.tag >= 0 && sender.tag < all.count else { return }
        activeWriteOp = all[sender.tag]
        refreshWriteOpButtons()
        targetLanguageField.isHidden = !(activeScene == .write && activeWriteOp == .translate)
        if activeWriteOp == .translate {
            targetLanguageField.becomeFirstResponder()
        }
    }

    private func refreshWriteOpButtons() {
        for (op, btn) in writeOpButtons {
            let active = (op == activeWriteOp)
            btn.backgroundColor = active ? V6Color.sendOrange : V6Color.surface
            btn.layer.borderColor = (active ? V6Color.sendOrange : V6Color.writeOptBorder).cgColor
            btn.setTitleColor(active ? V6Color.surface : V6Color.writeOptInk, for: .normal)
        }
    }

    @objc private func exitWriteTapped() {
        targetLanguageField.resignFirstResponder()
        selectScene(.ask, openPanel: false)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    // MARK: - Photo Attachment & Bundled Presets

    @objc private func attachButtonTapped() {
        guard !isRequestInFlight && !isPreparingPhoto else { return }
        omniInput.resignFirstResponder()
        targetLanguageField.resignFirstResponder()

        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            sheet.addAction(UIAlertAction(title: "Take Photo (Live Camera)", style: .default) { [weak self] _ in
                self?.presentImagePicker(sourceType: .camera)
            })
        }
        sheet.addAction(UIAlertAction(title: "Choose Photo / Screenshot", style: .default) { [weak self] _ in
            self?.presentImagePicker(sourceType: .photoLibrary)
        })
        sheet.addAction(UIAlertAction(title: "Grab Latest Screenshot", style: .default) { [weak self] _ in
            self?.attachLatestScreenshot()
        })

        let presets: [(String, String)] = [
            ("usps", "Sample: Fake USPS Scam SMS"),
            ("pill", "Sample: Amoxicillin Pill Bottle"),
            ("menu", "Sample: Foreign Ramen Menu"),
            ("lecture", "Sample lecture sheet"),
            ("bill", "Sample utility bill")
        ]
        for (key, title) in presets {
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.loadBundledPreset(key, autoFillDefaultPrompt: true)
            })
        }
        sheet.addAction(UIAlertAction(title: Copy.cancel, style: .cancel, handler: nil))
        sheet.popoverPresentationController?.sourceView = attachButton
        sheet.popoverPresentationController?.sourceRect = attachButton.bounds
        present(sheet, animated: true, completion: nil)
    }

    private func loadBundledPreset(_ key: String, autoFillDefaultPrompt: Bool) {
        let info: (resource: String, label: String, prompt: String, scene: SceneKind)
        switch key {
        case "usps":
            info = ("usps-scam", "Fake USPS Scam SMS", "Does this delivery message look suspicious?", .scam)
        case "pill":
            info = ("pill-bottle", "Amoxicillin Pill Bottle", "What is on this label, and what dose does it print?", .ask)
        case "menu":
            info = ("ramen-menu", "Foreign Ramen Menu", "Which dish is vegetarian, and any wheat allergens?", .menu)
        case "lecture":
            info = ("lecture-notes", "Sample lecture sheet", "What do I need to submit for the field report?", .ask)
        default:
            info = ("utility-bill", "Sample utility bill", "When is this bill due and how much do I owe?", .ask)
        }

        guard let url = Bundle.main.url(forResource: info.resource, withExtension: "jpg"),
              let jpeg = try? Data(contentsOf: url),
              let img = UIImage(data: jpeg) else {
            setComposeStatus("Could not load sample image.")
            return
        }

        selectScene(info.scene, openPanel: false)
        setAttachedPhoto(AttachedPhoto(jpeg: jpeg, image: img, label: info.label, presetKey: key))
        if autoFillDefaultPrompt && omniInput.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            omniInput.text = info.prompt
            lastInputWasDictated = false
            textViewDidChange(omniInput)
        }
        setComposeStatus(nil)
    }

    private func presentImagePicker(sourceType: UIImagePickerController.SourceType) {
        guard UIImagePickerController.isSourceTypeAvailable(sourceType) else { return }
        let picker = UIImagePickerController()
        picker.sourceType = sourceType
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let fromCamera = (picker.sourceType == .camera)
        picker.dismiss(animated: true) { [weak self] in
            guard let self = self else { return }
            let label = fromCamera ? "Camera capture" : "Chosen photo"
            self.isPreparingPhoto = true
            self.setComposeStatus("Preparing photo\u{2026}")
            self.syncOmnibarUI()

            if let url = info[.imageURL] as? URL {
                self.downscaler.makeUploadJPEG(from: url) { [weak self] res in
                    self?.finishDownscaling(res, label: label)
                }
            } else if let img = info[.originalImage] as? UIImage {
                self.downscaler.makeUploadJPEG(from: img) { [weak self] res in
                    self?.finishDownscaling(res, label: label)
                }
            } else {
                self.isPreparingPhoto = false
                self.setComposeStatus(Copy.photoNotRead)
                self.syncOmnibarUI()
            }
        }
    }

    private func attachLatestScreenshot() {
        let status = PHPhotoLibrary.authorizationStatus()
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization { [weak self] newStatus in
                DispatchQueue.main.async {
                    if newStatus == .authorized {
                        self?.fetchMostRecentScreenshot()
                    } else {
                        self?.setComposeStatus("Allow Photos access to grab your latest screenshot.")
                    }
                }
            }
            return
        }
        guard status == .authorized else {
            setComposeStatus("Allow Photos access in iOS Settings to grab screenshots.")
            return
        }
        fetchMostRecentScreenshot()
    }

    private func fetchMostRecentScreenshot() {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "(mediaSubtype & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.fetchLimit = 1

        var fetched = PHAsset.fetchAssets(with: .image, options: opts)
        if fetched.count == 0 {
            let fallback = PHFetchOptions()
            fallback.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            fallback.fetchLimit = 1
            fetched = PHAsset.fetchAssets(with: .image, options: fallback)
        }
        guard let asset = fetched.firstObject else {
            setComposeStatus("No screenshots or photos found in library.")
            return
        }

        isPreparingPhoto = true
        setComposeStatus("Preparing screenshot\u{2026}")
        syncOmnibarUI()

        let reqOpts = PHImageRequestOptions()
        reqOpts.isNetworkAccessAllowed = true
        reqOpts.deliveryMode = .highQualityFormat
        reqOpts.resizeMode = .exact

        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 1280, height: 1280),
            contentMode: .aspectFit,
            options: reqOpts
        ) { [weak self] image, info in
            let degraded = (info?[PHImageResultIsDegradedKey] as? NSNumber)?.boolValue ?? false
            if degraded { return }
            guard let self = self else { return }
            guard let img = image else {
                DispatchQueue.main.async {
                    self.isPreparingPhoto = false
                    self.setComposeStatus(Copy.photoNotRead)
                    self.syncOmnibarUI()
                }
                return
            }
            self.downscaler.makeUploadJPEG(from: img) { [weak self] res in
                self?.finishDownscaling(res, label: "Latest screenshot")
            }
        }
    }

    private func finishDownscaling(_ result: Result<Data, ImageDownscalerError>, label: String) {
        isPreparingPhoto = false
        switch result {
        case .success(let jpeg):
            if let img = UIImage(data: jpeg) {
                setAttachedPhoto(AttachedPhoto(jpeg: jpeg, image: img, label: label, presetKey: nil))
                setComposeStatus(nil)
            } else {
                setComposeStatus(Copy.photoNotPrepared)
            }
        case .failure:
            setComposeStatus(Copy.photoNotPrepared)
        }
        syncOmnibarUI()
    }

    private func setAttachedPhoto(_ photo: AttachedPhoto?) {
        attachedPhoto = photo
        if let photo = photo {
            trayThumb.image = photo.image
            trayLabel.text = photo.label
            photoTray.isHidden = false
            omniPlaceholder.text = "Ask about this photo (or tap Send)\u{2026}"
        } else {
            trayThumb.image = nil
            photoTray.isHidden = true
            omniPlaceholder.text = activeScene.placeholder
        }
        updateSceneSuggestionVisibility()
        syncOmnibarUI()
    }

    @objc private func removePhotoTapped() {
        setAttachedPhoto(nil)
    }

    // MARK: - Speech Dictation & Compact Speaker

    private func wireSpeechCallbacks() {
        speechListener.onStart = { [weak self] in
            guard let self = self else { return }
            self.updateMicButtonUI()
            self.setComposeStatus("Listening\u{2026} speak now, then tap Send or tap \u{1F3A4} to stop.")
        }

        speechListener.onPartial = { [weak self] partial in
            guard let self = self else { return }
            let clean = partial.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            let combined = self.dictationBasePrefix.isEmpty ? clean : (self.dictationBasePrefix + " " + clean)
            self.omniInput.text = ClippedText.clip(combined, limit: 4000)
            self.lastInputWasDictated = true
            self.recalculateInputHeight()
            self.omniPlaceholder.isHidden = !self.omniInput.text.isEmpty
            self.updateSceneSuggestionVisibility()
            self.syncOmnibarUI()
        }

        speechListener.onFinish = { [weak self] reason, transcript in
            guard let self = self else { return }
            self.updateMicButtonUI()
            let clean = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                let combined = self.dictationBasePrefix.isEmpty ? clean : (self.dictationBasePrefix + " " + clean)
                self.omniInput.text = ClippedText.clip(combined, limit: 4000)
                self.lastInputWasDictated = true
                self.setComposeStatus(nil)
            } else if reason == .denied || reason == .restricted || reason == .recognizerUnavailable {
                self.setComposeStatus("Speech recognition is unavailable. Type or use keyboard dictation.")
            } else {
                self.setComposeStatus(nil)
            }
            self.recalculateInputHeight()
            self.omniPlaceholder.isHidden = !self.omniInput.text.isEmpty
            self.updateSceneSuggestionVisibility()
            self.syncOmnibarUI()
        }

        speechReader.onStateChange = { [weak self] speaking in
            guard let self = self else { return }
            if !speaking, let btn = self.activeSpeakerButton {
                self.styleSpeakerButton(btn, active: false)
                self.activeSpeakerButton = nil
            }
        }
    }

    @objc private func micButtonTapped() {
        guard !isRequestInFlight && !isPreparingPhoto else { return }
        if speechListener.isActive {
            speechListener.stop()
        } else {
            startDictation()
        }
    }

    private func startDictation() {
        stopReadingAloud()
        omniInput.resignFirstResponder()
        targetLanguageField.resignFirstResponder()
        dictationBasePrefix = omniInput.text.trimmingCharacters(in: .whitespacesAndNewlines)
        speechListener.start()
        updateMicButtonUI()
        syncOmnibarUI()
    }

    private func updateMicButtonUI() {
        let recording = speechListener.isActive
        micButton.backgroundColor = recording ? V6Color.recordingRed : V6Color.canvas
        micButton.setTitleColor(recording ? V6Color.surface : V6Color.ink, for: .normal)
        micButton.layer.borderColor = (recording ? V6Color.recordingRed : V6Color.line).cgColor
        micButton.accessibilityLabel = recording ? "Stop dictation" : "Dictate message"
    }

    private func toggleSpeaker(_ button: UIButton, text: String) {
        let wasSame = (activeSpeakerButton === button && speechReader.isSpeaking)
        stopReadingAloud()
        if wasSame { return }
        activeSpeakerButton = button
        styleSpeakerButton(button, active: true)
        speechReader.speak([text])
    }

    private func stopReadingAloud() {
        if let btn = activeSpeakerButton {
            styleSpeakerButton(btn, active: false)
            activeSpeakerButton = nil
        }
        speechReader.stop()
    }

    private func styleSpeakerButton(_ button: UIButton, active: Bool) {
        button.backgroundColor = active ? V6Color.chipActiveFill : .clear
        button.layer.borderWidth = active ? 1.5 : 0
        button.layer.borderColor = active ? V6Color.sendOrange.cgColor : UIColor.clear.cgColor
        button.accessibilityLabel = active ? "Stop reading aloud" : "Read aloud"
    }

    // MARK: - Input Sizing & Keyboard Handling

    func textViewDidChange(_ textView: UITextView) {
        lastInputWasDictated = false
        setComposeStatus(nil)
        omniPlaceholder.isHidden = !textView.text.isEmpty
        recalculateInputHeight()
        updateSceneSuggestionVisibility()
        syncOmnibarUI()
    }

    private func recalculateInputHeight() {
        omniPlaceholder.isHidden = !omniInput.text.isEmpty
        let width = max(180, omniInput.bounds.width)
        let fitting = omniInput.sizeThatFits(CGSize(width: width, height: 120))
        let clamped = min(max(44, fitting.height), 96)
        omniInputHeightConstraint?.constant = clamped
        omniInput.isScrollEnabled = fitting.height > 96
    }

    private func setComposeStatus(_ message: String?) {
        if let msg = message, !msg.isEmpty {
            composeStatusLabel.text = msg
            composeStatusLabel.isHidden = false
        } else {
            composeStatusLabel.text = nil
            composeStatusLabel.isHidden = true
        }
    }

    private func syncOmnibarUI() {
        let hasText = !omniInput.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasPhoto = (attachedPhoto != nil)
        let busy = isRequestInFlight || isPreparingPhoto || speechListener.isActive
        let canSend = !busy && (hasText || hasPhoto)

        sendButton.isEnabled = canSend
        sendButton.alpha = canSend ? 1.0 : 0.45
        attachButton.isEnabled = !isRequestInFlight && !isPreparingPhoto
        omniInput.isEditable = !isRequestInFlight
    }

    @objc private func backgroundTapped() {
        omniInput.resignFirstResponder()
        targetLanguageField.resignFirstResponder()
    }

    private func wireKeyboardNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    @objc private func keyboardWillChange(_ note: Notification) {
        guard let info = note.userInfo,
              let endVal = info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let kbInView = view.convert(endVal.cgRectValue, from: nil)
        let safeBottom = view.safeAreaInsets.bottom
        let overlap = max(0, view.bounds.height - kbInView.origin.y - safeBottom)
        let duration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25

        omnibarBottomConstraint?.constant = -overlap
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        }
        if overlap > 0 {
            scrollToBottom(animated: true)
        }
    }

    // MARK: - Unified `/v1/turn` Send & Render Pipeline

    @objc private func sendButtonTapped() {
        guard !isRequestInFlight && !isPreparingPhoto && !speechListener.isActive else { return }

        let rawText = omniInput.text ?? ""
        if rawText.utf16.count > 4000 {
            setComposeStatus("Shorten your message to 4,000 characters before sending.")
            return
        }
        let trimmedText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentPhoto = attachedPhoto
        guard !trimmedText.isEmpty || sentPhoto != nil else { return }

        let hint: String?
        switch activeScene {
        case .remind: hint = "reminder"
        case .scam: hint = "scam"
        case .write: hint = activeWriteOp.rawValue
        default: hint = nil
        }
        let targetLang = (hint == "translate") ? targetLanguageField.text?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let wasDictated = lastInputWasDictated

        omniInput.resignFirstResponder()
        targetLanguageField.resignFirstResponder()
        stopReadingAloud()
        clearFailedBotCard()
        setComposeStatus(nil)

        emptyHero.isHidden = true
        chatScroll.isHidden = false
        sceneSuggestionBar.isHidden = true

        requestGeneration += 1
        let gen = requestGeneration
        isRequestInFlight = true
        mascotSprite.setState(.working)
        syncOmnibarUI()

        let userRow = makeUserMessageRow(text: trimmedText, photo: sentPhoto?.image)
        messagesStack.addArrangedSubview(userRow)

        let pendingLabel: String
        if sentPhoto != nil {
            pendingLabel = "Analyzing photo\u{2026}"
        } else if activeScene == .write && (activeWriteOp == .tone || activeWriteOp == .rewrite) {
            pendingLabel = "Polishing text\u{2026}"
        } else {
            pendingLabel = "Thinking\u{2026}"
        }
        let botCard = makePendingBotCard(statusText: pendingLabel)
        messagesStack.addArrangedSubview(botCard.row)
        scrollToBottom(animated: true)

        let settings = dependencies.settings
        turnService.sendTurn(
            text: trimmedText,
            imageJPEG: sentPhoto?.jpeg,
            presetKey: sentPhoto?.presetKey,
            hint: hint,
            targetLanguage: targetLang,
            contextData: conversationContextJSON,
            mode: settings.mode,
            scenario: settings.fixtureScenario,
            baseURL: settings.backendURL
        ) { [weak self] outcome in
            guard let self = self, self.requestGeneration == gen else { return }
            self.isRequestInFlight = false

            switch outcome {
            case .success(let turn):
                self.conversationContextJSON = turn.rawContextJSON
                self.modeBadgeLabel.text = (turn.source == .fixture) ? "Test data" : "Ready \u{00B7} Ask, snap, or paste"
                self.mascotSprite.setState(.done)

                if turn.action == nil, let prevChoices = self.activeActionChoiceContainer {
                    prevChoices.isHidden = true
                    self.activeActionChoiceContainer = nil
                }

                let speakerBtn = self.populateResolvedBotCard(botCard.card, with: turn, sentPhoto: sentPhoto != nil)

                if trimmedText == AssistantHubViewController.askFollowupTrigger {
                    let chipRow = self.makeFollowupChipRow(prompt: AssistantHubViewController.askFollowupPrompt)
                    self.messagesStack.addArrangedSubview(chipRow)
                }

                // Clear composer only after 200 OK
                self.omniInput.text = ""
                self.setAttachedPhoto(nil)
                self.activeWriteOp = .tone
                self.refreshWriteOpButtons()
                self.targetLanguageField.text = ""
                self.selectScene(.ask, openPanel: false)
                self.recalculateInputHeight()
                self.syncOmnibarUI()
                self.scrollToBottom(animated: true)

                if wasDictated && turn.kind == .answer && sentPhoto == nil {
                    self.toggleSpeaker(speakerBtn, text: turn.spokenText)
                }
                self.lastInputWasDictated = false

            case .failure(let message, let retryable, let statusOffline, let statusDegraded):
                self.mascotSprite.setState(.idle)
                if statusOffline {
                    self.modeBadgeLabel.text = "Offline"
                } else if statusDegraded {
                    self.modeBadgeLabel.text = "Degraded"
                }
                // Keep user's draft & attached photo intact; remove optimistic user bubble
                self.messagesStack.removeArrangedSubview(userRow)
                userRow.removeFromSuperview()
                self.populateFailedBotCard(botCard.card, row: botCard.row, message: message, retryable: retryable)
                self.syncOmnibarUI()
                self.scrollToBottom(animated: true)
            }
        }
    }

    private func clearFailedBotCard() {
        if let failed = failedBotCard {
            messagesStack.removeArrangedSubview(failed)
            failed.removeFromSuperview()
            failedBotCard = nil
        }
    }

    // MARK: - Chat Bubble & Bot Card Builders

    private func makeUserMessageRow(text: String, photo: UIImage?) -> UIView {
        let bubble = UIView()
        bubble.translatesAutoresizingMaskIntoConstraints = false
        bubble.backgroundColor = V6Color.chipActiveFill
        bubble.layer.cornerRadius = 14

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 6

        if let photo = photo {
            let iv = UIImageView(image: photo)
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.layer.cornerRadius = 8
            NSLayoutConstraint.activate([
                iv.widthAnchor.constraint(lessThanOrEqualToConstant: 180),
                iv.heightAnchor.constraint(lessThanOrEqualToConstant: 120)
            ])
            stack.addArrangedSubview(iv)
        }

        if !text.isEmpty {
            let lbl = UILabel()
            lbl.translatesAutoresizingMaskIntoConstraints = false
            lbl.text = text
            lbl.font = UIFont.systemFont(ofSize: 13.5)
            lbl.textColor = V6Color.ink
            lbl.numberOfLines = 0
            stack.addArrangedSubview(lbl)
        }

        bubble.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -11)
        ])

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [spacer, bubble])
        row.axis = .horizontal
        bubble.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.84).isActive = true
        return row
    }

    private func makePendingBotCard(statusText: String) -> (row: UIView, card: UIView) {
        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = V6Color.surface
        card.layer.cornerRadius = 14
        card.layer.borderWidth = 1
        card.layer.borderColor = V6Color.line.cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.05
        card.layer.shadowRadius = 4
        card.layer.shadowOffset = CGSize(width: 0, height: 2)

        let mascot = MascotCompanionView.makePendingThinkingView()
        let lbl = UILabel()
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.text = statusText
        lbl.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        lbl.textColor = V6Color.muted
        lbl.numberOfLines = 2

        let pendingRow = UIStackView(arrangedSubviews: [mascot, lbl])
        pendingRow.translatesAutoresizingMaskIntoConstraints = false
        pendingRow.axis = .horizontal
        pendingRow.alignment = .center
        pendingRow.spacing = 10
        card.addSubview(pendingRow)

        NSLayoutConstraint.activate([
            pendingRow.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            pendingRow.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            pendingRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            pendingRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11)
        ])

        let trailingSpacer = UIView()
        let row = UIStackView(arrangedSubviews: [card, trailingSpacer])
        row.axis = .horizontal
        card.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.92).isActive = true
        return (row, card)
    }

    private func populateResolvedBotCard(_ card: UIView, with turn: TurnSuccess, sentPhoto: Bool) -> UIButton {
        for sub in card.subviews {
            sub.removeFromSuperview()
        }

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 7

        if turn.source == .fixture {
            let pill = UILabel()
            pill.translatesAutoresizingMaskIntoConstraints = false
            pill.text = "  Test data  "
            pill.font = UIFont.systemFont(ofSize: 10.5, weight: .bold)
            pill.textColor = V6Color.fixtureTagInk
            pill.backgroundColor = V6Color.fixtureTagFill
            pill.layer.cornerRadius = 9
            pill.clipsToBounds = true
            pill.heightAnchor.constraint(equalToConstant: 19).isActive = true
            let pillRow = UIStackView(arrangedSubviews: [pill, UIView()])
            pillRow.axis = .horizontal
            stack.addArrangedSubview(pillRow)
        }

        let obs = (turn.kind == .photo) ? turn.photoObservation : (sentPhoto ? turn.contextObservation : nil)
        if let obs = obs,
           let risk = obs.risk,
           (obs.kind == .message || risk.level != .low) {
            stack.addArrangedSubview(RiskBannerView(risk: risk))
            if turn.kind != .photo && !obs.keyPoints.isEmpty {
                for pt in obs.keyPoints.prefix(3) {
                    stack.addArrangedSubview(makeBodyLabel("\u{2022} " + pt, size: 12.5, color: V6Color.keyPointInk))
                }
            }
        }

        let speakerBtn = ClosureButton(type: .system)
        speakerBtn.translatesAutoresizingMaskIntoConstraints = false
        speakerBtn.setTitle("\u{1F50A}", for: .normal)
        speakerBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13)
        speakerBtn.layer.cornerRadius = 13
        styleSpeakerButton(speakerBtn, active: false)
        NSLayoutConstraint.activate([
            speakerBtn.widthAnchor.constraint(equalToConstant: 26),
            speakerBtn.heightAnchor.constraint(equalToConstant: 26)
        ])

        let spoken = turn.spokenText
        speakerBtn.addActionClosure { [weak self, weak speakerBtn] in
            guard let self = self, let btn = speakerBtn else { return }
            self.toggleSpeaker(btn, text: spoken)
        }

        if turn.kind == .writing, let draftText = turn.writingResult {
            stack.addArrangedSubview(makeBodyLabel(draftText, size: 13.5, color: V6Color.ink))

            let copyBtn = ClosureButton(type: .system)
            styleMiniButton(copyBtn, title: Copy.copy)
            copyBtn.addActionClosure { [weak copyBtn] in
                UIPasteboard.general.string = draftText
                copyBtn?.setTitle(Copy.copied, for: .normal)
            }
            let footerRow = UIStackView(arrangedSubviews: [copyBtn, UIView(), speakerBtn])
            footerRow.axis = .horizontal
            footerRow.alignment = .center
            stack.addArrangedSubview(footerRow)
        } else {
            if turn.kind == .photo, let photoObs = turn.photoObservation {
                let titleLbl = makeBodyLabel(photoObs.title, size: 14, color: V6Color.ink, bold: true)
                stack.addArrangedSubview(titleLbl)
                for pt in photoObs.keyPoints {
                    stack.addArrangedSubview(makeBodyLabel("\u{2022} " + pt, size: 12.5, color: V6Color.keyPointInk))
                }
            }

            let replyBody = turn.sentences.joined(separator: " ")
            stack.addArrangedSubview(makeBodyLabel(replyBody, size: 13.5, color: V6Color.ink))

            if let initialAction = turn.action {
                let confirmBox = buildActionConfirmBox(
                    initialAction: initialAction,
                    clarification: turn.needsClarification,
                    speakerButton: speakerBtn
                )
                stack.addArrangedSubview(confirmBox)
            } else {
                let speakerRow = UIStackView(arrangedSubviews: [UIView(), speakerBtn])
                speakerRow.axis = .horizontal
                speakerRow.alignment = .center
                stack.addArrangedSubview(speakerRow)
            }
        }

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11)
        ])
        return speakerBtn
    }

    private func buildActionConfirmBox(initialAction: ActionItem,
                                       clarification: NeedsClarification?,
                                       speakerButton: UIButton) -> UIView {
        if let prev = activeActionChoiceContainer {
            prev.isHidden = true
        }

        let box = DashedConfirmBoxView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.backgroundColor = V6Color.canvas
        box.layer.cornerRadius = 8

        var currentAction = initialAction
        var currentClarification = clarification

        let prefix = (initialAction.type == .event) ? "Calendar Event Draft \u{00B7} " : "Reminder Draft \u{00B7} "
        let headerLbl = makeBodyLabel(prefix + initialAction.title, size: 12.5, color: V6Color.ink, bold: true)

        let detailLbl = makeBodyLabel("", size: 12, color: V6Color.muted)
        let updateDetailText: () -> Void = { [weak self, weak detailLbl] in
            guard let detailLbl = detailLbl else { return }
            var parts: [String] = []
            if let startStr = currentAction.start, let dt = TurnService.parseISO8601(startStr) {
                let fmt = DateFormatter()
                fmt.dateStyle = .medium
                fmt.timeStyle = .short
                parts.append(fmt.string(from: dt))
            } else {
                if let dayStr = TurnService.actionDateString(in: self?.conversationContextJSON) {
                    parts.append(dayStr)
                }
                parts.append("Choose a time")
            }
            if let rec = currentAction.recurrence, rec != .none {
                parts.append(rec.rawValue)
            }
            if let times = currentAction.times, !times.isEmpty {
                parts.append(times.joined(separator: ", "))
            }
            if let days = currentAction.days, !days.isEmpty {
                parts.append(days.map { $0.rawValue }.joined(separator: ", "))
            }
            detailLbl.text = parts.joined(separator: " \u{00B7} ")
        }
        updateDetailText()

        let boxStack = UIStackView(arrangedSubviews: [headerLbl, detailLbl])
        boxStack.translatesAutoresizingMaskIntoConstraints = false
        boxStack.axis = .vertical
        boxStack.alignment = .fill
        boxStack.spacing = 5

        if let clar = clarification, !clar.options.isEmpty {
            let choicesRow = UIStackView()
            choicesRow.axis = .horizontal
            choicesRow.spacing = 6
            choicesRow.distribution = .fillEqually
            self.activeActionChoiceContainer = choicesRow

            for opt in clar.options {
                let choiceBtn = ClosureButton(type: .system)
                styleMiniButton(choiceBtn, title: opt.label)
                choiceBtn.addActionClosure { [weak self, weak choicesRow] in
                    guard let self = self, !self.isRequestInFlight else { return }
                    let applied = TurnService.applyingClarificationChoice(
                        opt,
                        to: currentAction,
                        in: self.conversationContextJSON
                    )
                    currentAction = applied.updatedAction
                    currentClarification = nil
                    self.conversationContextJSON = applied.updatedContext
                    choicesRow?.isHidden = true
                    updateDetailText()
                }
                choicesRow.addArrangedSubview(choiceBtn)
            }
            boxStack.addArrangedSubview(choicesRow)
        }

        let reviewBtn = ClosureButton(type: .system)
        reviewBtn.translatesAutoresizingMaskIntoConstraints = false
        let initialBtnTitle = (initialAction.type == .event) ? "Review & Save Event" : "Review & Save Reminder"
        reviewBtn.setTitle(initialBtnTitle, for: .normal)
        reviewBtn.setTitleColor(V6Color.surface, for: .normal)
        reviewBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        reviewBtn.backgroundColor = V6Color.sendOrange
        reviewBtn.layer.cornerRadius = 7
        reviewBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        reviewBtn.addActionClosure { [weak self, weak reviewBtn, weak detailLbl] in
            guard let self = self else { return }
            self.stopReadingAloud()
            let source = ConfirmationSource(action: currentAction, needsClarification: currentClarification)
            ConfirmationCardViewController.present(
                from: self,
                source: source,
                dependencies: self.dependencies,
                onSaved: { [weak self, weak reviewBtn, weak detailLbl] in
                    guard let self = self else { return }
                    self.conversationContextJSON = TurnService.clearingSavedAction(in: self.conversationContextJSON)
                    reviewBtn?.setTitle("\u{2713} Saved on iPhone", for: .normal)
                    reviewBtn?.backgroundColor = Palette.rgb(0x15803D)
                    reviewBtn?.isEnabled = false
                    detailLbl?.text = "Saved to iOS " + (currentAction.type == .event ? "Calendar" : "Reminders")
                }
            )
        }

        let bottomActionRow = UIStackView(arrangedSubviews: [reviewBtn, UIView(), speakerButton])
        bottomActionRow.axis = .horizontal
        bottomActionRow.alignment = .center
        boxStack.addArrangedSubview(bottomActionRow)

        box.addSubview(boxStack)
        NSLayoutConstraint.activate([
            boxStack.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
            boxStack.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
            boxStack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 9),
            boxStack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -9)
        ])
        return box
    }

    private func populateFailedBotCard(_ card: UIView, row: UIView, message: String, retryable: Bool) {
        for sub in card.subviews {
            sub.removeFromSuperview()
        }
        failedBotCard = row

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 8

        let msgLbl = makeBodyLabel(message + " Your draft is here.", size: 13, color: V6Color.ink)
        stack.addArrangedSubview(msgLbl)

        if retryable {
            let retryBtn = ClosureButton(type: .system)
            styleMiniButton(retryBtn, title: Copy.retry)
            retryBtn.addActionClosure { [weak self] in
                self?.sendButtonTapped()
            }
            stack.addArrangedSubview(retryBtn)
        }

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 11),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -11)
        ])
    }

    private func makeFollowupChipRow(prompt: String) -> UIView {
        let btn = ClosureButton(type: .system)
        styleMiniButton(btn, title: prompt)
        btn.addActionClosure { [weak self] in
            guard let self = self,
                  !self.isRequestInFlight,
                  self.attachedPhoto == nil,
                  self.omniInput.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            self.omniInput.text = prompt
            self.lastInputWasDictated = false
            self.textViewDidChange(self.omniInput)
            self.omniInput.becomeFirstResponder()
        }
        let row = UIStackView(arrangedSubviews: [btn, UIView()])
        row.axis = .horizontal
        return row
    }

    private func makeBodyLabel(_ text: String, size: CGFloat, color: UIColor, bold: Bool = false) -> UILabel {
        let lbl = UILabel()
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.text = text
        lbl.font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        lbl.textColor = color
        lbl.numberOfLines = 0
        return lbl
    }

    private func styleMiniButton(_ button: UIButton, title: String) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(title, for: .normal)
        button.setTitleColor(V6Color.ink, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        button.backgroundColor = V6Color.line
        button.layer.cornerRadius = 7
        button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
    }

    private func scrollToBottom(animated: Bool) {
        view.layoutIfNeeded()
        let bottomOffset = max(0, chatScroll.contentSize.height - chatScroll.bounds.height + chatScroll.contentInset.bottom)
        if bottomOffset > 0 {
            chatScroll.setContentOffset(CGPoint(x: 0, y: bottomOffset), animated: animated)
        }
    }
}

// MARK: - Helper Views

private final class DashedConfirmBoxView: UIView {
    private let dashedBorder = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        dashedBorder.strokeColor = Palette.rgb(0x9A9186).cgColor
        dashedBorder.fillColor = nil
        dashedBorder.lineDashPattern = [4, 3]
        dashedBorder.lineWidth = 1
        layer.addSublayer(dashedBorder)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        dashedBorder.frame = bounds
        dashedBorder.path = UIBezierPath(roundedRect: bounds, cornerRadius: 8).cgPath
    }
}

private final class ClosureButton: UIButton {
    private var handler: (() -> Void)?

    func addActionClosure(_ block: @escaping () -> Void) {
        self.handler = block
        addTarget(self, action: #selector(invoked), for: .touchUpInside)
    }

    @objc private func invoked() {
        handler?()
    }
}
