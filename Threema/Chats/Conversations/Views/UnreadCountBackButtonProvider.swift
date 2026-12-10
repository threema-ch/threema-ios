import SwiftUI
import ThreemaMacros
import UIKit

/// Builds the back button showing the unread count. Updates are debounced.
@MainActor
final class UnreadCountBackButtonProvider {

    /// Same delay as in `ChatProfileView`
    private static let debounce = Duration.milliseconds(500)

    private let displayScale: () -> CGFloat
    private var debounceTask: Task<Void, Never>?

    init(displayScale: @escaping () -> CGFloat) {
        self.displayScale = displayScale
    }

    deinit {
        debounceTask?.cancel()
    }

    func makeBackButton(
        unread: Int,
        completion: @escaping (UIBarButtonItem) -> Void
    ) {
        debounceTask?.cancel()

        debounceTask = Task { @MainActor in
            guard await (try? Task.sleep(for: Self.debounce)) != nil else {
                return
            }

            completion(backButton(unread: unread))
        }
    }

    private func backButton(unread: Int) -> UIBarButtonItem {
        let backButton: UIBarButtonItem

        if #available(iOS 26.0, *) {
            backButton = UIBarButtonItem(
                image: unreadCountImage(count: unread),
                style: .plain,
                target: nil,
                action: nil
            )
        }
        else {
            var backButtonTitle = " "

            if unread > 0 {
                backButtonTitle = String(unread)
            }

            backButton = UIBarButtonItem(title: backButtonTitle, style: .plain, target: nil, action: nil)
        }

        backButton.accessibilityLabel = String.localizedStringWithFormat(
            #localize("chat_back_button_accessibility"),
            unread
        )

        return backButton
    }

    private func unreadCountImage(count: Int) -> UIImage? {
        guard count > 0 else {
            return nil
        }

        let renderer = ImageRenderer(content: UnreadCountBackButtonView(count: count))
        renderer.scale = displayScale()

        return renderer.uiImage
    }
}
