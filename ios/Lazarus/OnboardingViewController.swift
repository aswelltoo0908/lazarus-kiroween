// The first-launch Onboarding_Screen (voice-assistant Requirements 2.2 to 2.6, 18.1, 18.2).
// One sentence per tab, the Privacy_Copy, and "Get Started". It requests no permission and
// reads no photos, microphone audio, reminders, or calendars.
import UIKit
import LazarusKit

final class OnboardingViewController: UIViewController {

    private let settings: AppSettingsStore
    private let onGetStarted: () -> Void

    init(settings: AppSettingsStore, onGetStarted: @escaping () -> Void) {
        self.settings = settings
        self.onGetStarted = onGetStarted
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder aDecoder: NSCoder) {
        return nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let page = ScrollingStackView(spacing: 16)
        page.install(in: self)

        let title = UIFactory.makeLabel(text: Copy.onboardingTitle, style: .title1)
        title.accessibilityTraits = UIAccessibilityTraits.header
        page.addArranged(title)

        let sentences = [Copy.onboardingVisual,
                         Copy.onboardingVoice,
                         Copy.onboardingWrite,
                         Copy.onboardingSettings]
        for sentence in sentences {
            page.addArranged(UIFactory.makeLabel(text: sentence, style: .body))
        }

        page.addArranged(UIFactory.makeLabel(text: Copy.privacy,
                                             style: .callout,
                                             color: Palette.textSecondary))

        let button = UIFactory.makeButton(title: Copy.getStarted, style: .primary)
        button.accessibilityLabel = Copy.getStarted
        button.addTarget(self, action: #selector(getStartedTapped), for: .touchUpInside)
        page.addArranged(button)
    }

    @objc private func getStartedTapped() {
        settings.onboardingDone = true
        onGetStarted()
    }
}
