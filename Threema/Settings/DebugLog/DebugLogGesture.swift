import UIKit

/// Calls `handler` when two fingers rest on the window for 3 seconds, see `RootCoordinator.showDebugLogIfAllowed()`
final class DebugLogGesture: NSObject {

    private let handler: @MainActor () -> Void

    private lazy var recognizer: UILongPressGestureRecognizer = {
        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(didLongPress))
        recognizer.numberOfTouchesRequired = 2
        recognizer.minimumPressDuration = 3
        // Must neither take nor delay the touches of the views below
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        return recognizer
    }()

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    /// On the window, so it also works on presented screens
    @MainActor
    func install(on window: UIWindow) {
        window.addGestureRecognizer(recognizer)
    }

    @MainActor @objc private func didLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else {
            return
        }
        handler()
    }
}

// MARK: - UIGestureRecognizerDelegate

extension DebugLogGesture: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === recognizer
    }
}
