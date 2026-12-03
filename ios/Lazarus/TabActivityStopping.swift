import UIKit

/// A tab screen that can stop its ongoing activity (Requirement 1.6).
///
/// The Voice and Write screens conform. The tab bar delegate calls
/// `stopActivity()` on the previously selected tab's screen when the selection
/// changes. Voice stops read-aloud and ends any listening session without
/// sending; Write stops read-aloud. Input text and the last result stay in
/// memory.
///
/// A tab's root may be wrapped in a `UINavigationController`. Use
/// `UIViewController.tabActivityStopper` to find the conforming screen.
protocol TabActivityStopping: AnyObject {
    /// Stops speech playback and listening. Must be safe to call repeatedly
    /// and when nothing is active.
    func stopActivity()
}

extension UIViewController {
    /// The `TabActivityStopping` screen for this tab root, or nil.
    ///
    /// Unwraps a `UINavigationController` by checking its `topViewController`
    /// first, then its remaining `viewControllers` from the top down. Otherwise
    /// checks the controller itself.
    var tabActivityStopper: TabActivityStopping? {
        if let navigation = self as? UINavigationController {
            if let top = navigation.topViewController as? TabActivityStopping {
                return top
            }
            for controller in navigation.viewControllers.reversed() {
                if let stopper = controller as? TabActivityStopping {
                    return stopper
                }
            }
            return nil
        }
        return self as? TabActivityStopping
    }
}
