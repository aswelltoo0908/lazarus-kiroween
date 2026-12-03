// App entry point. AppDelegate owns the window; there is no scene support (iOS 12.0 target).
// On launch it makes sure a Device_Token exists in the Keychain (visual-intelligence 2.1, 2.2)
// and builds the shared dependencies that screens receive by injection.
import UIKit
import LazarusKit

/// The shared app dependencies, built once at launch and passed to each screen's initializer.
final class AppDependencies {
    let settings: AppSettingsStore
    let tokenStore: TokenStore
    let apiClient: APIClient
    let analysisService: AnalysisService
    let eventKitSaver: EventKitSaving

    init(settings: AppSettingsStore = AppSettingsStore(),
         tokenStore: TokenStore = TokenStore(storage: KeychainTokenStorage()),
         apiClient: APIClient = APIClient(),
         eventKitSaver: EventKitSaving = EventKitSaver()) {
        self.eventKitSaver = eventKitSaver
        self.settings = settings
        self.tokenStore = tokenStore
        self.apiClient = apiClient
        self.analysisService = AnalysisService(apiClient: apiClient, tokenStore: tokenStore)
    }
}

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    /// Set in `application(_:didFinishLaunchingWithOptions:)`.
    private(set) var dependencies: AppDependencies?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let dependencies = AppDependencies()
        // Creates and stores a Device_Token if none is stored, else reuses it (2.1, 2.2).
        dependencies.tokenStore.ensureDeviceToken()
        self.dependencies = dependencies

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = Palette.background
        // Onboarding_Flag absent or false shows the Onboarding_Screen first (1.1, 1.3).
        if dependencies.settings.onboardingDone {
            window.rootViewController = makeTabBarController(dependencies: dependencies)
        } else {
            window.rootViewController = OnboardingViewController(
                settings: dependencies.settings,
                onGetStarted: { [weak self] in self?.showTabBar() })
        }
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    /// Swaps the root to the tab bar with Visual selected (1.4).
    private func showTabBar() {
        guard let window = window, let dependencies = dependencies else { return }
        let tabBar = makeTabBarController(dependencies: dependencies)
        window.rootViewController = tabBar
    }

    private func makeTabBarController(dependencies: AppDependencies) -> UITabBarController {
        let tabBar = UITabBarController()
        tabBar.viewControllers = makeTabs(dependencies: dependencies)
        tabBar.selectedIndex = 0
        tabBar.delegate = tabSwitchHandler
        tabSwitchHandler.selected = tabBar.selectedViewController
        return tabBar
    }

    private let tabSwitchHandler = TabSwitchHandler()

    /// Tabs in order: Visual, Voice, Write, Settings (1.2).
    private func makeTabs(dependencies: AppDependencies) -> [UIViewController] {
        var tabs: [UIViewController] = []
        tabs.append(makeTab(UINavigationController(
            rootViewController: HomeViewController(dependencies: dependencies)), title: Copy.tabVisual))
        let askService = AskService(apiClient: dependencies.apiClient, tokenStore: dependencies.tokenStore)
        tabs.append(makeTab(UINavigationController(
            rootViewController: VoiceViewController(dependencies: dependencies,
                                                    askService: askService,
                                                    speechListener: SpeechListener())),
            title: Copy.tabVoice))
        let writeService = WriteService(apiClient: dependencies.apiClient, tokenStore: dependencies.tokenStore)
        tabs.append(makeTab(UINavigationController(
            rootViewController: WriteViewController(dependencies: dependencies, writeService: writeService)),
            title: Copy.tabWrite))
        tabs.append(makeTab(UINavigationController(
            rootViewController: SettingsViewController(dependencies: dependencies)), title: Copy.settings))
        return tabs
    }

    /// Text-only tab item: no image, so titles scale with Dynamic Type.
    private func makeTab(_ controller: UIViewController, title: String) -> UIViewController {
        controller.tabBarItem = UITabBarItem(title: title, image: nil, selectedImage: nil)
        controller.tabBarItem.accessibilityLabel = title
        return controller
    }
}

/// Stops the previously selected tab's activity when the selection changes (1.6).
final class TabSwitchHandler: NSObject, UITabBarControllerDelegate {
    var selected: UIViewController?

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        if let previous = selected, previous !== viewController {
            previous.tabActivityStopper?.stopActivity()
        }
        selected = viewController
    }
}
