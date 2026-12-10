import UIKit

/// Shows icon for other Threema type
///
/// Use in combination with `Contact.showOtherThreemaTypeIcon`.
///
/// If you overlay it on the profile picture it should appear at the leading bottom and be 35 % of its size.
final class OtherThreemaTypeImageView: UIImageView {

    private var themeObserver: (any NSObjectProtocol)?

    init() {
        super.init(image: ThreemaUtility.otherThreemaTypeIcon)
        
        configureView()
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let themeObserver {
            NotificationCenter.default.removeObserver(themeObserver)
        }
    }
    
    private func configureView() {
        widthAnchor.constraint(equalTo: heightAnchor).isActive = true
        
        accessibilityIgnoresInvertColors = true
        
        accessibilityLabel = ThreemaUtility.otherThreemaTypeAccessibilityLabel

        // The icon is drawn in the colors of the current theme
        themeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name(rawValue: kNotificationColorThemeChanged),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.image = ThreemaUtility.otherThreemaTypeIcon
        }
    }
}
