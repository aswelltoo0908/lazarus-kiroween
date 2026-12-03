// App settings persisted in UserDefaults: the mode, the Backend_URL, and the selected
// Fixture_Scenario (visual-intelligence Requirement 12.1, 12.3, 12.4, 12.5, 12.6).
// Only non-secret values live here. The Device_Token and the Judge_Invite_Code are Keychain-only,
// through TokenStore.
import Foundation
import LazarusKit

final class AppSettingsStore {

    /// Namespaced UserDefaults keys. Do not rename: changing a key drops the saved setting.
    enum Key {
        static let mode = "lazarus.mode"
        static let backendURL = "lazarus.backendURL"
        static let fixtureScenario = "lazarus.fixtureScenario"
        static let onboardingDone = "lazarus.onboardingDone"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Mode

    /// The active mode. Fixture_Mode whenever no valid Backend_URL is saved, whatever mode is
    /// stored (12.1). Otherwise the stored mode, or `AppMode.defaultMode` if none is stored.
    var mode: AppMode {
        guard backendURL != nil else {
            return .fixture
        }
        guard let raw = defaults.string(forKey: Key.mode), let stored = AppMode(rawValue: raw) else {
            return AppMode.defaultMode
        }
        return stored
    }

    /// Stores the mode. Refuses `.live` while no valid Backend_URL is saved: returns false and
    /// leaves Fixture_Mode in place, so the Settings_Screen can show
    /// "Enter an https:// address first." (12.4). Returns true when the mode was stored.
    @discardableResult
    func setMode(_ newMode: AppMode) -> Bool {
        if newMode == .live && backendURL == nil {
            defaults.set(AppMode.fixture.rawValue, forKey: Key.mode)
            return false
        }
        defaults.set(newMode.rawValue, forKey: Key.mode)
        return true
    }

    // MARK: - Backend_URL

    /// The saved Backend_URL. A stored value that no longer passes `APIClient.validBackendURL`
    /// counts as no URL saved.
    var backendURL: URL? {
        guard let stored = defaults.string(forKey: Key.backendURL) else {
            return nil
        }
        return APIClient.validBackendURL(stored)
    }

    /// Trims and validates `raw` with `APIClient.validBackendURL`, then saves it. An invalid value
    /// keeps the previous Backend_URL and returns false, so the Settings_Screen can show
    /// "Enter an https:// address." (12.3). Saving does not change the mode.
    @discardableResult
    func saveBackendURL(_ raw: String) -> Bool {
        guard let url = APIClient.validBackendURL(raw) else {
            return false
        }
        defaults.set(url.absoluteString, forKey: Key.backendURL)
        return true
    }

    /// Removes the Backend_URL and switches to Fixture_Mode (12.5).
    func clearBackendURL() {
        defaults.removeObject(forKey: Key.backendURL)
        defaults.set(AppMode.fixture.rawValue, forKey: Key.mode)
    }

    // MARK: - Fixture_Scenario

    /// The Fixture_Scenario used in Fixture_Mode (13.2). Defaults to "USPS scam text" (13.1);
    /// an unknown stored value also reads as the default.
    var fixtureScenario: FixtureScenario {
        get {
            guard let raw = defaults.string(forKey: Key.fixtureScenario),
                  let scenario = FixtureScenario(rawValue: raw) else {
                return FixtureScenario.defaultScenario
            }
            return scenario
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.fixtureScenario)
        }
    }

    // MARK: - Onboarding_Flag

    /// The Onboarding_Flag (voice-assistant Requirements 1.1, 2.1, 2.5). False until the user taps
    /// "Get Started" on the Onboarding_Screen. Absent reads as false.
    var onboardingDone: Bool {
        get {
            return defaults.bool(forKey: Key.onboardingDone)
        }
        set {
            defaults.set(newValue, forKey: Key.onboardingDone)
        }
    }
}
