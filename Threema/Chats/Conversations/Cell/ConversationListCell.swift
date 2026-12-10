import ThreemaFramework
import UIKit

final class ConversationListCell: UICollectionViewListCell {

    var conversationConfiguration: ConversationCellContentConfiguration? {
        didSet {
            setNeedsUpdateConfiguration()
        }
    }

    var onSwipeStateChange: ((ConversationListCell, _ isSwiped: Bool) -> Void)?

    /// VoiceOver reads the whole row at once instead of each label on its own. While a group call is active, the row
    /// and its group call button are two elements, so the button is reached right after its row.
    override var accessibilityElements: [Any]? {
        get {
            guard let groupCallButton = conversationContentView?.groupCallAccessibilityElement else {
                return nil
            }
            return [rowAccessibilityElement, groupCallButton]
        }
        set {
            super.accessibilityElements = newValue
        }
    }

    private var isSwiped = false

    private var separatorLeadingConstraint: NSLayoutConstraint?
    private weak var separatorAlignedContentView: ConversationCellContentView?

    private lazy var rowAccessibilityElement = RowAccessibilityElement(cell: self)

    private var conversationContentView: ConversationCellContentView? {
        contentView as? ConversationCellContentView
            ?? contentView.subviews.lazy.compactMap { $0 as? ConversationCellContentView }.first
    }

    // MARK: - Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        accessories = [.multiselect(displayed: .whenEditing)]
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Configuration

    override func updateConfiguration(using state: UICellConfigurationState) {
        if state.isSwiped != isSwiped {
            isSwiped = state.isSwiped
            onSwipeStateChange?(self, isSwiped)
        }

        contentConfiguration = conversationConfiguration
        accessibilityLabel = conversationConfiguration?.accessibilityLabel
        updateAccessibilityElementMode()

        var background = UIBackgroundConfiguration.listCell().updated(for: state)
        if state.isSelected || state.isHighlighted {
            background.backgroundColor = .systemGray4
        }
        backgroundConfiguration = background

        alignSeparatorWithText()
    }

    private func updateAccessibilityElementMode() {
        let isRowElement = conversationContentView?.groupCallAccessibilityElement == nil
        guard isAccessibilityElement != isRowElement else {
            return
        }

        isAccessibilityElement = isRowElement
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// The profile picture scales with the content size category, so the separator follows the text instead of a
    /// fixed inset
    private func alignSeparatorWithText() {
        guard let conversationContentView, conversationContentView !== separatorAlignedContentView else {
            return
        }

        separatorLeadingConstraint?.isActive = false
        let constraint = separatorLayoutGuide.leadingAnchor.constraint(
            equalTo: conversationContentView.textLeadingAnchor
        )
        constraint.isActive = true
        separatorLeadingConstraint = constraint
        separatorAlignedContentView = conversationContentView
    }

    // MARK: - Row accessibility element

    /// Stands in for the cell while it is an accessibility container, keeping its label, traits and actions (e.g. the
    /// swipe actions UIKit provides)
    private final class RowAccessibilityElement: UIAccessibilityElement {

        private weak var cell: ConversationListCell?

        init(cell: ConversationListCell) {
            self.cell = cell
            super.init(accessibilityContainer: cell)
        }

        override var accessibilityLabel: String? {
            get {
                cell?.accessibilityLabel
            }
            set { }
        }

        override var accessibilityTraits: UIAccessibilityTraits {
            get {
                cell?.accessibilityTraits ?? .none
            }
            set { }
        }

        override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
            get {
                cell?.accessibilityCustomActions
            }
            set { }
        }

        override var accessibilityFrame: CGRect {
            get {
                guard let cell else {
                    return .zero
                }
                return UIAccessibility.convertToScreenCoordinates(cell.bounds, in: cell)
            }
            set { }
        }

        override var accessibilityActivationPoint: CGPoint {
            get {
                guard let cell, let contentView = cell.conversationContentView else {
                    return .zero
                }
                let point = contentView.convert(contentView.rowActivationPoint, to: cell)
                return UIAccessibility.convertToScreenCoordinates(CGRect(origin: point, size: .zero), in: cell).origin
            }
            set { }
        }
    }
}
