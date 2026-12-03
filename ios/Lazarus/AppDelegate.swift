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

    init(settings: AppSettingsStore = AppSettingsStore(),
         tokenStore: TokenStore = TokenStore(storage: KeychainTokenStorage()),
         apiClient: APIClient = APIClient()) {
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
        window.rootViewController = UINavigationController(
            rootViewController: HomeViewController(dependencies: dependencies))
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
