import GroupCalls
import ThreemaFramework
import ThreemaMacros
import UIKit

final class ConversationCellContentView: UIView, UIContentView {
    
    // MARK: - Configuration constants

    enum Config {
        static let profilePictureSize: CGFloat = 56
        static let maxProfilePictureSize: CGFloat = 70
        static let contentMargins: CGFloat = 8
        static let horizontalInset: CGFloat = 8
        static let profilePictureMessageSpace: CGFloat = 15
        static let nameMessageSpace: CGFloat = 3
        static let previewTextStyle: UIFont.TextStyle = .subheadline
        static let dateTextStyle: UIFont.TextStyle = .footnote
        static let nameDateLastMessageStateStackViewSpacing: CGFloat = 5
        static let dateLastMessageStateSpacing: CGFloat = 4
        /// Distance of the display state symbol's center from the trailing edge, so symbols of different widths stay
        /// centered on the icons below
        static let displayStateCenterTrailingDistance: CGFloat = 9
        static let previewStackViewHorizontalSpacing: CGFloat = 4
        static let iconsStackViewSpacing: CGFloat = 2
        static let displayStateConfiguration = UIImage.SymbolConfiguration(
            textStyle: Config.dateTextStyle,
            scale: .small
        )
        static let noteGroupConfiguration = UIImage.SymbolConfiguration(
            textStyle: Config.dateTextStyle,
            scale: .medium
        )
        static let lockImageConfiguration = UIImage.SymbolConfiguration(
            textStyle: Config.dateTextStyle,
            scale: .medium
        )
        static let typingIconConfiguration = UIImage.SymbolConfiguration(
            textStyle: .body,
            scale: .medium
        )
        static let iconsConfiguration = UIImage.SymbolConfiguration(
            textStyle: .body,
            scale: .medium
        )
    }

    // MARK: - Content configuration

    var configuration: UIContentConfiguration {
        didSet {
            guard let newConfig = configuration as? ConversationCellContentConfiguration else {
                return
            }
            let oldConfig = oldValue as? ConversationCellContentConfiguration

            // Updates can arrive inside an animated snapshot (e.g. a pinned row moving to the top). Shown views would
            // then animate in from their stale frames, so the new layout is applied without animation.
            UIView.performWithoutAnimation {
                apply(newConfig, previous: oldConfig)
                if window != nil {
                    layoutIfNeeded()
                }
            }
        }
    }
    
    /// Leading edge of the name and preview, which moves with the scaled profile picture
    var textLeadingAnchor: NSLayoutXAxisAnchor {
        mainStackView.leadingAnchor
    }

    /// Exposed to VoiceOver next to the row while a group call is active
    var groupCallAccessibilityElement: UIView? {
        groupCallJoinButton.isHidden ? nil : groupCallJoinButton
    }

    /// Center of the profile picture, where activating the row does not hit the group call button
    var rowActivationPoint: CGPoint {
        profilePictureView.convert(
            CGPoint(x: profilePictureView.bounds.midX, y: profilePictureView.bounds.midY),
            to: self
        )
    }

    // MARK: - Views

    private lazy var profilePictureView: ProfilePictureImageView = {
        let imageView = ProfilePictureImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.isAccessibilityElement = false
        return imageView
    }()

    private lazy var badgeCountView: BadgeCountView = {
        let view = BadgeCountView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private lazy var nameLabel: UILabel = {
        let label = UILabel()
        label.font = UIFont.preferredFont(forTextStyle: .body).bold()
        label.textColor = .label
        label.numberOfLines = 1
        label.adjustsFontForContentSizeCategory = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .vertical)
        return label
    }()

    private lazy var dateLabel: UILabel = {
        let label = UILabel()
        label.font = UIFont.preferredFont(forTextStyle: Config.dateTextStyle)
        label.textColor = .secondaryLabel
        label.numberOfLines = 1
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }()

    private lazy var displayStateImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .center
        imageView.accessibilityIgnoresInvertColors = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.required, for: .vertical)
        imageView.setContentHuggingPriority(.required, for: .horizontal)
        imageView.setContentHuggingPriority(.required, for: .vertical)
        return imageView
    }()

    private lazy var previewLabel: UILabel = {
        let label = UILabel()
        label.font = UIFont.preferredFont(forTextStyle: Config.previewTextStyle)
        label.textColor = .secondaryLabel
        label.numberOfLines = 2
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private lazy var groupCallJoinButton: UIButton = {
        var buttonConfig = UIButton.Configuration.borderedProminent()
        buttonConfig.title = #localize("group_call_join_button_title")
        buttonConfig.buttonSize = .small
        buttonConfig.cornerStyle = .capsule
        buttonConfig.baseForegroundColor = Colors.textProminentButton

        let button = UIButton(configuration: buttonConfig)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.isHidden = true
        button.addTarget(self, action: #selector(groupCallButtonTapped), for: .touchUpInside)
        return button
    }()

    @objc private func groupCallButtonTapped() {
        (configuration as? ConversationCellContentConfiguration)?.onGroupCallTap?()
    }

    private lazy var typingIndicatorImageView: UIImageView = {
        let image = UIImage(
            systemName: "ellipsis.bubble.fill",
            withConfiguration: Config.typingIconConfiguration
        )?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.addSymbolEffect(.variableColor.cumulative.dimInactiveLayers)
        imageView.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView.setContentHuggingPriority(.required, for: .horizontal)
        imageView.accessibilityIgnoresInvertColors = true
        return imageView
    }()

    private lazy var dndImageView: UIImageView = {
        let imageView = UIImageView(
            image: UIImage(
                systemName: "bell.fill",
                withConfiguration: Config.iconsConfiguration
            )?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
        )
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView.setContentHuggingPriority(.required, for: .horizontal)
        imageView.accessibilityIgnoresInvertColors = true
        return imageView
    }()

    private lazy var pinImageView: UIImageView = {
        let image = UIImage(
            systemName: "pin.circle.fill",
            withConfiguration: Config.iconsConfiguration
        )?.withTintColor(.pin, renderingMode: .alwaysOriginal)
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView.setContentHuggingPriority(.required, for: .horizontal)
        imageView.accessibilityIgnoresInvertColors = true
        return imageView
    }()

    private lazy var iconsStackView: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [
            dndImageView, pinImageView, typingIndicatorImageView, groupCallJoinButton,
        ])
        stackView.axis = .horizontal
        stackView.spacing = Config.iconsStackViewSpacing
        stackView.alignment = .center
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.setContentHuggingPriority(.required, for: .horizontal)
        return stackView
    }()

    private lazy var dateStatusView: UIView = {
        let view = BaselineForwardingView()
        view.baselineView = dateLabel
        view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dateLabel)
        view.addSubview(displayStateImageView)
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }()

    private lazy var topRowStackView: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [nameLabel, dateStatusView])
        stackView.axis = .horizontal
        stackView.alignment = .firstBaseline
        stackView.spacing = Config.nameDateLastMessageStateStackViewSpacing
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private lazy var previewRowStackView: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [previewLabel, iconsStackView])
        stackView.axis = .horizontal
        stackView.alignment = .top
        stackView.spacing = Config.previewStackViewHorizontalSpacing
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private lazy var mainStackView: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [topRowStackView, previewRowStackView])
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.spacing = Config.nameMessageSpace
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private lazy var constantScaler = UIFontMetrics(forTextStyle: Config.dateTextStyle)

    private var scaledProfilePictureSize: CGFloat {
        let scaledSize = constantScaler.scaledValue(
            for: Config.profilePictureSize,
            compatibleWith: traitCollection
        )
        return min(scaledSize, Config.maxProfilePictureSize)
    }

    private var profilePictureWidthConstraint: NSLayoutConstraint?
    private var profilePictureHeightConstraint: NSLayoutConstraint?
    private var previewHeightConstraint: NSLayoutConstraint?
    private var dateTrailingConstraint: NSLayoutConstraint?
    private var displayStateCenterXConstraint: NSLayoutConstraint?
    /// Centers the icons vertically next to both preview lines, inactive for accessibility sizes
    private lazy var iconsHeightConstraint = iconsStackView.heightAnchor
        .constraint(equalTo: previewRowStackView.heightAnchor)

    // MARK: - Lifecycle

    init(configuration: ConversationCellContentConfiguration) {
        self.configuration = configuration
        super.init(frame: .zero)
        setUpViewsAndConstraints()
        apply(configuration, previous: nil)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in
            view.updateAccessibilityLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func supports(_ configuration: UIContentConfiguration) -> Bool {
        configuration is ConversationCellContentConfiguration
    }

    // MARK: - Setup

    private func setUpViewsAndConstraints() {
        typingIndicatorImageView.isHidden = true
        dndImageView.isHidden = true
        pinImageView.isHidden = true

        addSubview(profilePictureView)
        addSubview(mainStackView)
        addSubview(badgeCountView)

        let margins = layoutMarginsGuide

        let previewHeightConstraint = previewRowStackView.heightAnchor
            .constraint(equalToConstant: previewHeight())
        self.previewHeightConstraint = previewHeightConstraint

        let profilePictureWidthConstraint = profilePictureView.widthAnchor
            .constraint(equalToConstant: scaledProfilePictureSize)
        let profilePictureHeightConstraint = profilePictureView.heightAnchor
            .constraint(equalToConstant: scaledProfilePictureSize)
        self.profilePictureWidthConstraint = profilePictureWidthConstraint
        self.profilePictureHeightConstraint = profilePictureHeightConstraint

        let dateTrailingConstraint = dateLabel.trailingAnchor.constraint(
            equalTo: dateStatusView.trailingAnchor,
            constant: -dateTrailingInset()
        )
        self.dateTrailingConstraint = dateTrailingConstraint

        let displayStateCenterXConstraint = displayStateImageView.centerXAnchor.constraint(
            equalTo: dateStatusView.trailingAnchor,
            constant: -displayStateCenterTrailingDistance()
        )
        self.displayStateCenterXConstraint = displayStateCenterXConstraint

        NSLayoutConstraint.activate([
            dateLabel.leadingAnchor.constraint(equalTo: dateStatusView.leadingAnchor),
            dateLabel.topAnchor.constraint(equalTo: dateStatusView.topAnchor),
            dateLabel.bottomAnchor.constraint(equalTo: dateStatusView.bottomAnchor),
            dateTrailingConstraint,
            displayStateCenterXConstraint,
            displayStateImageView.centerYAnchor.constraint(equalTo: dateLabel.centerYAnchor),
        ])

        NSLayoutConstraint.activate([
            profilePictureView.leadingAnchor.constraint(
                equalTo: margins.leadingAnchor,
                constant: Config.horizontalInset
            ),
            profilePictureView.centerYAnchor.constraint(equalTo: centerYAnchor),
            profilePictureHeightConstraint,
            profilePictureWidthConstraint,
            badgeCountView.topAnchor.constraint(equalTo: profilePictureView.topAnchor),
            badgeCountView.trailingAnchor.constraint(equalTo: profilePictureView.trailingAnchor),

            mainStackView.leadingAnchor.constraint(
                equalTo: profilePictureView.trailingAnchor,
                constant: Config.profilePictureMessageSpace
            ),
            mainStackView.topAnchor.constraint(equalTo: topAnchor, constant: Config.contentMargins),
            mainStackView.trailingAnchor.constraint(
                equalTo: margins.trailingAnchor,
                constant: -Config.horizontalInset
            ),
            mainStackView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Config.contentMargins),

            previewHeightConstraint,
        ])

        // Baseline-aligned stack views bound their arranged subviews by inequalities only, which leaves the height
        // of the top row open while the cell is sized. Optional, so a taller date still fits.
        let topRowHeightConstraints = [
            nameLabel.topAnchor.constraint(equalTo: topRowStackView.topAnchor),
            nameLabel.bottomAnchor.constraint(equalTo: topRowStackView.bottomAnchor),
        ]
        for constraint in topRowHeightConstraints {
            constraint.priority = .defaultHigh
        }
        NSLayoutConstraint.activate(topRowHeightConstraints)

        updateAccessibilityLayout()
    }

    /// Fixed two-line height
    private func previewHeight() -> CGFloat {
        let label = UILabel()
        label.font = UIFont.preferredFont(forTextStyle: Config.previewTextStyle)
        label.numberOfLines = 2
        label.adjustsFontForContentSizeCategory = true
        label.text = "\n"
        return label.sizeThatFits(
            CGSize(width: Double.greatestFiniteMagnitude, height: Double.greatestFiniteMagnitude)
        ).height
    }

    private func displayStateCenterTrailingDistance() -> CGFloat {
        constantScaler.scaledValue(for: Config.displayStateCenterTrailingDistance, compatibleWith: traitCollection)
    }

    private func dateTrailingInset() -> CGFloat {
        constantScaler.scaledValue(for: Config.dateLastMessageStateSpacing, compatibleWith: traitCollection)
            + 2 * displayStateCenterTrailingDistance()
    }

    private func updateAccessibilityLayout() {
        let isAccessibility = traitCollection.preferredContentSizeCategory.isAccessibilityCategory

        nameLabel.numberOfLines = isAccessibility ? 2 : 1

        // The icons stay next to the preview: centered on both lines, or at the top of them for accessibility sizes
        if isAccessibility {
            topRowStackView.axis = .vertical
            topRowStackView.alignment = .leading
            iconsHeightConstraint.isActive = false
        }
        else {
            topRowStackView.axis = .horizontal
            topRowStackView.alignment = .firstBaseline
            iconsHeightConstraint.isActive = true
        }

        previewHeightConstraint?.constant = previewHeight()
        profilePictureWidthConstraint?.constant = scaledProfilePictureSize
        profilePictureHeightConstraint?.constant = scaledProfilePictureSize
        dateTrailingConstraint?.constant = -dateTrailingInset()
        displayStateCenterXConstraint?.constant = -displayStateCenterTrailingDistance()
    }

    // MARK: - Apply

    private func attributedStringsEqual(
        _ lhs: NSAttributedString?,
        _ rhs: NSAttributedString?
    ) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            true
        case let (lhs?, rhs?):
            lhs.isEqual(to: rhs)
        default:
            false
        }
    }

    private func apply(
        _ configuration: ConversationCellContentConfiguration,
        previous: ConversationCellContentConfiguration?
    ) {
        if previous?.profilePicture != configuration.profilePicture {
            profilePictureView.info = configuration.profilePicture
        }

        if !attributedStringsEqual(previous?.name, configuration.name) {
            nameLabel.attributedText = configuration.name
        }

        if !attributedStringsEqual(previous?.preview, configuration.preview) {
            previewLabel.attributedText = configuration.preview
        }

        if previous == nil || previous?.date != configuration.date {
            // Stays visible without a date: the name is aligned to its baseline and the display state symbol to its
            // center
            dateLabel.text = configuration.date ?? "\u{200B}"
        }

        if previous?.displayStateToken != configuration.displayStateToken {
            displayStateImageView.image = configuration.displayStateImage
            displayStateImageView.isHidden = configuration.displayStateImage == nil
        }

        // A negative count means marked as unread: show the badge without a number
        if previous?.badgeCount != configuration.badgeCount {
            if configuration.badgeCount != 0 {
                let countText = configuration.badgeCount > 0 ? String(configuration.badgeCount) : ""
                badgeCountView.updateCountLabel(to: countText)
                badgeCountView.isHidden = false
            }
            else {
                badgeCountView.isHidden = true
            }
        }

        if previous?.isPinned != configuration.isPinned {
            pinImageView.isHidden = !configuration.isPinned
        }

        if previous?.isTyping != configuration.isTyping {
            typingIndicatorImageView.isHidden = !configuration.isTyping
        }

        if previous?.dndToken != configuration.dndToken {
            dndImageView.image = configuration.dndImage
            dndImageView.isHidden = configuration.dndImage == nil
        }

        if previous?.groupCall != configuration.groupCall {
            if let groupCallState = configuration.groupCall {
                let buttonText: String =
                    switch groupCallState {
                    case let .active(isJoined):
                        isJoined
                            ? #localize("group_call_open_button_title")
                            : #localize("group_call_join_button_title")
                    }
                groupCallJoinButton.configuration?.title = buttonText
                groupCallJoinButton.isHidden = false
            }
            else {
                groupCallJoinButton.isHidden = true
                groupCallJoinButton.configuration?.title = #localize("group_call_join_button_title")
            }
        }

        iconsStackView.isHidden = dndImageView.isHidden
            && pinImageView.isHidden
            && typingIndicatorImageView.isHidden
            && groupCallJoinButton.isHidden
    }
}

// MARK: - Baseline forwarding

/// Aligns by the baseline of a subview, so a container lines up with the labels next to it
private final class BaselineForwardingView: UIView {
    weak var baselineView: UIView?

    override var forFirstBaselineLayout: UIView {
        baselineView ?? super.forFirstBaselineLayout
    }

    override var forLastBaselineLayout: UIView {
        baselineView ?? super.forLastBaselineLayout
    }
}
