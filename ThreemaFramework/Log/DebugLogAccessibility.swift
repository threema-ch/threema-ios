import SwiftUI
import ThreemaMacros

/// Opens the debug log screen from the VoiceOver actions rotor, because VoiceOver doesn't pass the two-finger long
/// press to the app. The app sets `handler`, so screens of this framework (e.g. DualLock) can offer it too.
public enum DebugLogAccessibility {
    /// Opens the debug log screen if allowed, returns whether it is shown
    @MainActor
    public static var handler: (@MainActor () -> Bool)?

    /// Name of the action in the actions rotor
    public static var actionName: String {
        #localize("settings_advanced_debug_log_section_header")
    }
}

// MARK: - View

extension View {
    /// Adds the debug log action to the actions rotor of the accessibility elements in this view, see
    /// `DebugLogAccessibility`
    public func debugLogAccessibilityAction() -> some View {
        accessibilityAction(named: Text(DebugLogAccessibility.actionName)) {
            // The action type doesn't guarantee the main thread
            Task { @MainActor in
                DebugLogAccessibility.handler?()
            }
        }
    }
}
