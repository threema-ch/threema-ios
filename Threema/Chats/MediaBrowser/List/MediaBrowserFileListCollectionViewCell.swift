import ThreemaFramework
import ThreemaMacros
import UIKit

/// Row of a file in the media browser list: file icon with state, file name, and below "date · size" with the sender
/// at the trailing edge
///
/// Icon, state and size text follow `MessageFileTapView` in the chat.
final class MediaBrowserFileListCollectionViewCell: UICollectionViewListCell, Reusable {

    private enum Configuration {
        static let insets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        /// Horizontal space between file icon and file info
        static let iconAndInfoSpace: CGFloat = 12
        /// Vertical space between name and metadata
        static let nameAndMetadataSpace: CGFloat = 4
        /// Minimal space between date and size, and the sender
        static let dateAndSenderSpace: CGFloat = 8
        /// Offset of the state circle from the file icon, like in the chat
        static let stateCircleOffsetFromIcon: CGFloat = 3
        static let stateCircleMaximumContentSizeCategory = UIContentSizeCategory.extraExtraExtraLarge
        /// Icon alpha if the data is not available anymore, like in the chat
        static let unavailableIconAlpha: CGFloat = 0.6
        static let iconShadowOpacity: Float = 0.2
        static let iconShadowRadius: CGFloat = 2
        static let iconShadowOffset = CGSize(width: 0, height: 1)
        static let metadataSeparator = " · "
    }

    /// File message to show
    var fileMessage: FileMessage? {
        didSet {
            updateView()
        }
    }

    // MARK: - Private properties

    private lazy var fileSizeFormatter = ByteCountFormatter()

    private lazy var progressFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        return formatter
    }()

    // MARK: - Subviews

    private lazy var fileIcon: FileIcon = {
        let fileIcon = FileIcon()
        fileIcon.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Lifts the white document off the white background
        fileIcon.layer.shadowColor = UIColor.black.cgColor
        fileIcon.layer.shadowOpacity = Configuration.iconShadowOpacity
        fileIcon.layer.shadowRadius = Configuration.iconShadowRadius
        fileIcon.layer.shadowOffset = Configuration.iconShadowOffset
        fileIcon.translatesAutoresizingMaskIntoConstraints = false
        return fileIcon
    }()

    private lazy var blobStateCircle: GrayCircleView = {
        let circle = GrayCircleView(sfSymbolName: "arrow.down")
        // The file icon has a fixed size, so the circle only grows a bit
        circle.maximumContentSizeCategory = Configuration.stateCircleMaximumContentSizeCategory
        circle.translatesAutoresizingMaskIntoConstraints = false
        return circle
    }()

    private lazy var nameLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        // If the name is truncated we should try to show at least the extension
        label.lineBreakMode = .byTruncatingMiddle
        return label
    }()

    private lazy var dateAndSizeLabel: UILabel = {
        let label = Self.metadataLabel()
        // The size and the progress are always shown completely
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
        return label
    }()

    private lazy var senderLabel = Self.metadataLabel()

    /// Date and size at the leading, sender at the trailing edge, stacked for accessibility sizes
    private lazy var metadataStack: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [dateAndSizeLabel, senderLabel])
        stackView.spacing = Configuration.dateAndSenderSpace
        stackView.alignment = .firstBaseline
        return stackView
    }()

    private lazy var infoStack: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [nameLabel, metadataStack])
        stackView.axis = .vertical
        stackView.spacing = Configuration.nameAndMetadataSpace
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    // MARK: - Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        // VoiceOver reads the row as one element
        isAccessibilityElement = true
        // Checkmark while selecting
        accessories = [.multiselect(displayed: .whenEditing)]

        configureLayout()
        updateMetadataAxis()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: Self, _) in
            cell.updateMetadataAxis()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()

        fileMessage = nil
    }

    // MARK: - Layout

    private func configureLayout() {
        contentView.addSubview(fileIcon)
        contentView.addSubview(blobStateCircle)
        contentView.addSubview(infoStack)

        NSLayoutConstraint.activate([
            fileIcon.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor,
                constant: Configuration.insets.leading
            ),
            fileIcon.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            fileIcon.topAnchor.constraint(
                greaterThanOrEqualTo: contentView.topAnchor,
                constant: Configuration.insets.top
            ),

            blobStateCircle.leadingAnchor.constraint(
                equalTo: fileIcon.leadingAnchor,
                constant: -Configuration.stateCircleOffsetFromIcon
            ),
            blobStateCircle.bottomAnchor.constraint(
                equalTo: fileIcon.bottomAnchor,
                constant: Configuration.stateCircleOffsetFromIcon
            ),

            infoStack.leadingAnchor.constraint(
                equalTo: fileIcon.trailingAnchor,
                constant: Configuration.iconAndInfoSpace
            ),
            infoStack.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor,
                constant: -Configuration.insets.trailing
            ),
            infoStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Configuration.insets.top),
            infoStack.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor,
                constant: -Configuration.insets.bottom
            ),

            // The separator starts below the text like in other lists
            separatorLayoutGuide.leadingAnchor.constraint(equalTo: infoStack.leadingAnchor),
        ])
    }

    private static func metadataLabel() -> UILabel {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func updateMetadataAxis() {
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            metadataStack.axis = .vertical
            metadataStack.alignment = .leading
            senderLabel.textAlignment = .natural
            senderLabel.numberOfLines = 0
        }
        else {
            metadataStack.axis = .horizontal
            metadataStack.alignment = .firstBaseline
            senderLabel.textAlignment = traitCollection.layoutDirection == .rightToLeft ? .left : .right
            senderLabel.numberOfLines = 1
        }
    }

    // MARK: - Update

    private func updateView() {
        guard let fileMessage else {
            fileIcon.setFileSymbol(to: .noSymbol)
            blobStateCircle.isHidden = true
            nameLabel.text = nil
            dateAndSizeLabel.text = nil
            senderLabel.text = nil
            accessibilityLabel = nil
            accessibilityHint = nil
            accessibilityTraits = .none
            return
        }

        let blobDisplayState = fileMessage.blobDisplayState

        // Icon & state
        if blobDisplayState == .dataDeleted {
            fileIcon.setFileSymbol(to: .customSFSymbol(named: "rectangle.portrait.slash.fill"))
        }
        else {
            fileIcon.setFileSymbol(to: .extension(fileMessage.extension))
        }

        switch blobDisplayState {
        case .dataDeleted, .fileNotFound:
            fileIcon.alpha = Configuration.unavailableIconAlpha
        default:
            fileIcon.alpha = 1.0
        }

        // Deleted data is already shown by the icon
        if blobDisplayState != .dataDeleted, let symbolName = blobDisplayState.symbolName {
            blobStateCircle.updateSymbol(to: symbolName)
            blobStateCircle.isHidden = false
        }
        else {
            blobStateCircle.isHidden = true
        }

        // Name & metadata
        nameLabel.text = fileMessage.name
        dateAndSizeLabel.text = [
            DateFormatter.relativeMediumDate(for: fileMessage.date),
            sizeOrStateText(for: fileMessage),
        ]
        .filter { !$0.isEmpty }
        .joined(separator: Configuration.metadataSeparator)
        senderLabel.text = fileMessage.localizedSenderName

        accessibilityLabel = [
            nameLabel.text,
            // "Caption: …" like in the chat, empty without caption
            (fileMessage as? MessageAccessibility)?.customAccessibilityLabel,
            dateAndSizeLabel.text,
            senderLabel.text,
        ]
        .compactMap(\.self)
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
        // "Double tap to open" and button like in the chat
        accessibilityHint = (fileMessage as? MessageAccessibility)?.customAccessibilityHint
        accessibilityTraits = (fileMessage as? MessageAccessibility)?.customAccessibilityTrait ?? .none
    }

    private func sizeOrStateText(for fileMessage: FileMessage) -> String {
        let fileSize = fileSizeFormatter.string(for: fileMessage.dataBlobFileSize) ?? ""

        switch fileMessage.blobDisplayState {
        case .remote, .pending, .processed, .uploaded, .sendingError:
            return fileSize

        case let .downloading(progress: progress), let .uploading(progress: progress):
            guard let progressString = progressFormatter.string(from: Double(progress) as NSNumber) else {
                return fileSize
            }
            return "\(fileSize) (\(progressString))"

        case .dataDeleted:
            return #localize("file_deleted_title")

        case .fileNotFound:
            return #localize("file_not_found_title")
        }
    }
}

// MARK: - Preview

#if DEBUG

    #Preview("States") {
        let previewData = MediaBrowserPreviewData()
        return MediaBrowserPreviewCellsViewController<MediaBrowserFileListCollectionViewCell>(
            samples: previewData.fileSamples
        ) { cell, sample in
            cell.fileMessage = previewData.message(for: sample, as: FileMessage.self)
        }
    }

    #Preview("Selecting") {
        let previewData = MediaBrowserPreviewData()
        let viewController = MediaBrowserPreviewCellsViewController<MediaBrowserFileListCollectionViewCell>(
            samples: previewData.fileSamples
        ) { cell, sample in
            cell.fileMessage = previewData.message(for: sample, as: FileMessage.self)
        }
        viewController.loadViewIfNeeded()
        viewController.collectionView.isEditing = true
        return viewController
    }

#endif
