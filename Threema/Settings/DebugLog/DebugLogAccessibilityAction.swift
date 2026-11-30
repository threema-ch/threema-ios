import ThreemaFramework
import UIKit

/// Opens the debug log screen from the VoiceOver actions rotor of UIKit screens, see `DebugLogAccessibility` (for
/// SwiftUI use `debugLogAccessibilityAction()`)
@objc final class DebugLogAccessibilityAction: NSObject {

    @objc static func make() -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: DebugLogAccessibility.actionName) { _ in
            // VoiceOver calls this on the main thread, but the handler type doesn't guarantee it
            guard Thread.isMainThread else {
                Task { @MainActor in
                    DebugLogAccessibility.handler?()
                }
                return true
            }
            return MainActor.assumeIsolated {
                DebugLogAccessibility.handler?() ?? false
            }
        }
    }
}
