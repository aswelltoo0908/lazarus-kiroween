// App entry point. AppDelegate owns the window; there is no scene support (iOS 12.0 target).
// Bootstraps Device_Token in Keychain, defaults first-run devices to the live V6 cloud endpoint,
// plays the Mascot Splash intro, and mounts the V6 Unified Omnibar Hub as Tab 0.
import UIKit
import LazarusKit

/// Shared app dependencies built once at launch and passed to each screen.
final class AppDependencies {
    let settings: AppSettingsStore
    let tokenStore: TokenStore
    let apiClient: APIClient
    let analysisService: AnalysisService
    let turnService: TurnService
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
        self.turnService = TurnService(apiClient: apiClient, tokenStore: tokenStore)
    }
}

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    private static let defaultCloudEndpoint = "https://iyjuqlx2pmu3kfgnpguupgfuhi0auvkk.lambda-url.us-east-2.on.aws"
    private static let defaultCloudBootstrapKey = "lazarus.v6DefaultCloudBootstrapped"

    private(set) var dependencies: AppDependencies?
    private weak var hubController: AssistantHubViewController?
    private weak var mainTabBar: UITabBarController?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        configureGlobalAppearance()

        let dependencies = AppDependencies()
        dependencies.tokenStore.ensureDeviceToken()
        bootstrapLiveCloudIfNeeded(settings: dependencies.settings)
        self.dependencies = dependencies

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = Palette.rgb(0xFAF7F0)
        window.tintColor = Palette.primaryButtonBackground

        if dependencies.settings.onboardingDone {
            window.rootViewController = makeTabBarController(dependencies: dependencies)
        } else {
            window.rootViewController = OnboardingViewController(
                settings: dependencies.settings,
                onGetStarted: { [weak self] in self?.showTabBar() })
        }
        window.makeKeyAndVisible()
        SplashIntroView.play(over: window)
        self.window = window
        return true
    }

    func application(_ app: UIApplication,
                     open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.scheme?.lowercased() == "lazarus" else { return false }
        if dependencies?.settings.onboardingDone == false {
            dependencies?.settings.onboardingDone = true
            showTabBar()
        }
        mainTabBar?.selectedIndex = 0
        let host = url.host?.lowercased() ?? "ask"
        hubController?.activateFromShortcut(startVoice: host == "voice")
        return true
    }

    private func bootstrapLiveCloudIfNeeded(settings: AppSettingsStore) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: AppDelegate.defaultCloudBootstrapKey) else { return }
        defaults.set(true, forKey: AppDelegate.defaultCloudBootstrapKey)
        if settings.backendURL == nil {
            _ = settings.saveBackendURL(AppDelegate.defaultCloudEndpoint)
            _ = settings.setMode(.live)
        }
        settings.onboardingDone = true
    }

    private func configureGlobalAppearance() {
        UINavigationBar.appearance().barTintColor = Palette.cardSurface
        UINavigationBar.appearance().tintColor = Palette.primaryButtonBackground
        UINavigationBar.appearance().isTranslucent = false
        UINavigationBar.appearance().titleTextAttributes = [
            NSAttributedString.Key.foregroundColor: Palette.textPrimary
        ]

        UITabBar.appearance().barTintColor = Palette.cardSurface
        UITabBar.appearance().tintColor = Palette.primaryButtonBackground
        UITabBar.appearance().isTranslucent = false
    }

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
        self.mainTabBar = tabBar
        return tabBar
    }

    private let tabSwitchHandler = TabSwitchHandler()

    /// Tabs in order: Ask (V6 Unified Omnibar), Visual, Write, Settings.
    private func makeTabs(dependencies: AppDependencies) -> [UIViewController] {
        var tabs: [UIViewController] = []

        let hub = AssistantHubViewController(dependencies: dependencies,
                                             turnService: dependencies.turnService)
        self.hubController = hub
        tabs.append(makeTab(UINavigationController(rootViewController: hub), title: Copy.ask))

        let home = HomeViewController(dependencies: dependencies)
        tabs.append(makeTab(UINavigationController(rootViewController: home), title: "Visual"))

        let writeService = WriteService(apiClient: dependencies.apiClient, tokenStore: dependencies.tokenStore)
        let write = WriteViewController(dependencies: dependencies, writeService: writeService)
        tabs.append(makeTab(write, title: "Write"))

        let settings = SettingsViewController(dependencies: dependencies)
        tabs.append(makeTab(settings, title: Copy.settings))

        return tabs
    }

    private func makeTab(_ controller: UIViewController, title: String) -> UIViewController {
        controller.tabBarItem = UITabBarItem(title: title, image: nil, selectedImage: nil)
        return controller
    }
}

private final class TabSwitchHandler: NSObject, UITabBarControllerDelegate {
    weak var selected: UIViewController?

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        if let previous = selected, previous !== viewController {
            stopActivity(in: previous)
        }
        selected = viewController
    }

    private func stopActivity(in controller: UIViewController) {
        if let nav = controller as? UINavigationController {
            for child in nav.viewControllers {
                (child as? TabActivityStopping)?.stopActivity()
            }
        } else {
            (controller as? TabActivityStopping)?.stopActivity()
        }
    }
}
