#if DEBUG

    import ThreemaEssentials
    import ThreemaFramework
    import UIKit

    /// Conversation with media and files in every display state, in an in-memory store for the previews of the media
    /// browser
    final class MediaBrowserPreviewData {

        // MARK: - Types

        /// Message in the store, titled with the state it shows
        struct Sample {
            let title: String
            let objectID: NSManagedObjectID
        }

        private struct MessageSpec {
            let title: String
            var isOwn = false
            var type: FileMessageEntity.FileMessageBaseType = .media
            var mimeType = "image/jpeg"
            var fileName = "IMG_0001.jpg"
            var fileSize = 1_840_000
            /// Hue of the generated image, `nil` for no thumbnail
            var hue: CGFloat?
            var isPortrait = false
            var hasData = true
            var hasBlobID = true
            var hasEncryptionKey = true
            var progress: Float?
            var sendFailed = false
            var duration: Double?
            var caption: String?
        }

        private enum Configuration {
            static let contactIdentity = "PREVIEW1"
            static let contactFirstName = "Julia"
            static let contactLastName = "Muster"
            static let daysBetweenMessages = 9
            static let thumbnailSize = CGSize(width: 240, height: 240)
            static let imageSize = CGSize(width: 600, height: 600)
            static let portraitImageSize = CGSize(width: 450, height: 800)
            static let jpegQuality: CGFloat = 0.7
        }

        // MARK: - Public properties

        let entityManager: EntityManager
        let conversationID: NSManagedObjectID

        /// Images and videos, oldest first
        let mediaSamples: [Sample]
        /// Files sent as file, oldest first
        let fileSamples: [Sample]

        // MARK: - Lifecycle

        init() {
            let entityManager = PreviewPersistence().entityManager
            self.entityManager = entityManager

            let mediaSpecs = Self.mediaSpecs
            let fileSpecs = Self.fileSpecs

            let (conversationID, objectIDs) = entityManager.performAndWaitSave {
                let creator = entityManager.entityCreator

                let contact = creator.contactEntity(
                    identity: Configuration.contactIdentity,
                    publicKey: Data(repeating: 1, count: 32),
                    sortOrderFirstName: true
                )
                contact.setFirstName(to: Configuration.contactFirstName, sortOrderFirstName: true)
                contact.setLastName(to: Configuration.contactLastName, sortOrderFirstName: true)

                let conversation = creator.conversationEntity()
                conversation.contact = contact

                // Media and files alternate, so both span several months
                let specs: [MessageSpec] = zip(mediaSpecs, fileSpecs).flatMap { [$0, $1] }
                    + mediaSpecs.dropFirst(fileSpecs.count)
                    + fileSpecs.dropFirst(mediaSpecs.count)
                let messages = specs.enumerated().map { index, spec in
                    let daysAgo = (specs.count - index) * Configuration.daysBetweenMessages
                    return Self.makeMessage(
                        spec,
                        date: Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now,
                        in: conversation,
                        creator: creator
                    )
                }

                // Permanent object IDs, so they still identify the messages after the save
                let objects: [NSManagedObject] = [conversation] + messages
                try? conversation.managedObjectContext?.obtainPermanentIDs(for: objects)
                return (
                    conversation.objectID,
                    Dictionary(uniqueKeysWithValues: zip(specs.map(\.title), messages.map(\.objectID)))
                )
            }

            self.conversationID = conversationID
            self.mediaSamples = mediaSpecs.compactMap { spec in
                objectIDs[spec.title].map { Sample(title: spec.title, objectID: $0) }
            }
            self.fileSamples = fileSpecs.compactMap { spec in
                objectIDs[spec.title].map { Sample(title: spec.title, objectID: $0) }
            }
        }

        // MARK: - Public functions

        func makeItemManager(kind: MediaBrowserItemManager.Kind) -> MediaBrowserItemManager {
            MediaBrowserItemManager(
                kind: kind,
                conversationID: conversationID,
                entityManager: entityManager,
                willDeleteMessages: { _ in }
            )
        }

        /// Message of the sample as the given type, e.g. `FileMessage` or `ThumbnailDisplayMessage`
        func message<Message>(for sample: Sample, as type: Message.Type) -> Message? {
            entityManager.performAndWait {
                self.entityManager.entityFetcher.existingObject(with: sample.objectID) as? Message
            }
        }

        /// Shows the view below a navigation bar, filling the screen like in the media browser sheet
        @MainActor
        static func navigationController(embedding view: UIView) -> UINavigationController {
            let viewController = UIViewController()
            viewController.view.backgroundColor = .systemBackground
            viewController.view.addSubview(view)

            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: viewController.view.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: viewController.view.trailingAnchor),
                view.topAnchor.constraint(equalTo: viewController.view.topAnchor),
                view.bottomAnchor.constraint(equalTo: viewController.view.bottomAnchor),
            ])

            return UINavigationController(rootViewController: viewController)
        }

        // MARK: - Samples

        private static let mediaSpecs: [MessageSpec] = [
            MessageSpec(title: "Image", hue: 0.58),
            MessageSpec(title: "Image (own, uploaded)", isOwn: true, hue: 0.08),
            MessageSpec(
                title: "Portrait image with caption",
                hue: 0.33,
                isPortrait: true,
                caption: "Sunset at the lake"
            ),
            MessageSpec(
                title: "Video",
                mimeType: "video/mp4",
                fileName: "VID_0001.mp4",
                fileSize: 24_300_000,
                hue: 0.75,
                duration: 83
            ),
            MessageSpec(title: "Image (remote)", hue: 0.95, hasData: false),
            MessageSpec(
                title: "Video (downloading)",
                mimeType: "video/mp4",
                fileName: "VID_0002.mp4",
                fileSize: 8_100_000,
                hue: 0.5,
                hasData: false,
                progress: 0.45,
                duration: 12
            ),
            MessageSpec(title: "Image (own, uploading)", isOwn: true, hue: 0.15, hasBlobID: false, progress: 0.3),
            MessageSpec(title: "Image (own, sending failed)", isOwn: true, hue: 0.65, sendFailed: true),
            MessageSpec(title: "Image (data deleted)", hue: 0.42, hasData: false, hasBlobID: false),
            MessageSpec(title: "Image (no thumbnail)", hasData: false),
        ]

        private static let fileSpecs: [MessageSpec] = [
            MessageSpec(
                title: "File",
                type: .file,
                mimeType: "application/pdf",
                fileName: "Quarterly report.pdf",
                fileSize: 2_400_000
            ),
            MessageSpec(
                title: "File (own, long name)",
                isOwn: true,
                type: .file,
                mimeType: "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                fileName: "Minutes of the annual general meeting of the association 2026, final version.docx",
                fileSize: 86000
            ),
            MessageSpec(
                title: "File (remote)",
                type: .file,
                mimeType: "application/zip",
                fileName: "Photos.zip",
                fileSize: 18_200_000,
                hasData: false
            ),
            MessageSpec(
                title: "File (downloading)",
                type: .file,
                mimeType: "video/quicktime",
                fileName: "Holiday.mov",
                fileSize: 152_000_000,
                hasData: false,
                progress: 0.62
            ),
            MessageSpec(
                title: "File (own, uploading)",
                isOwn: true,
                type: .file,
                mimeType: "text/plain",
                fileName: "Notes.txt",
                fileSize: 4200,
                hasBlobID: false,
                progress: 0.35
            ),
            MessageSpec(
                title: "File (own, sending failed)",
                isOwn: true,
                type: .file,
                mimeType: "text/csv",
                fileName: "Expenses.csv",
                fileSize: 12000,
                sendFailed: true
            ),
            MessageSpec(
                title: "File (data deleted)",
                type: .file,
                mimeType: "application/pdf",
                fileName: "Invoice.pdf",
                fileSize: 310_000,
                hasData: false,
                hasBlobID: false
            ),
            MessageSpec(
                title: "File (not found)",
                type: .file,
                mimeType: "application/pdf",
                fileName: "Contract.pdf",
                fileSize: 540_000,
                hasData: false,
                hasEncryptionKey: false
            ),
        ]

        // MARK: - Helpers

        private static func makeMessage(
            _ spec: MessageSpec,
            date: Date,
            in conversation: ConversationEntity,
            creator: EntityCreator
        ) -> FileMessageEntity {
            let message = spec.isOwn
                ? creator.fileMessageEntity(in: conversation)
                : creator.fileMessageEntity(
                    messageID: BytesUtility.generateMessageID(),
                    date: date,
                    flags: nil,
                    forwardSecurityMode: 0,
                    in: conversation
                )

            message.date = date
            message.type = spec.type.rawValue as NSNumber
            message.mimeType = spec.mimeType
            message.fileName = spec.fileName
            message.fileSize = spec.fileSize as NSNumber
            message.caption = spec.caption
            message.blobID = spec.hasBlobID ? BytesUtility.generateBlobID() : nil
            message.encryptionKey = spec.hasEncryptionKey ? Data(repeating: 2, count: 32) : nil
            message.progress = spec.progress.map { NSNumber(value: $0) }
            message.sendFailed = spec.sendFailed as NSNumber
            if let duration = spec.duration {
                message.json = #"{"x":{"d":\#(duration)}}"#
            }

            let imageSize = spec.isPortrait ? Configuration.portraitImageSize : Configuration.imageSize
            if let hue = spec.hue {
                let thumbnail = makeImage(hue: hue, size: aspectFitting(imageSize, in: Configuration.thumbnailSize))
                if let data = thumbnail.jpegData(compressionQuality: Configuration.jpegQuality) {
                    message.thumbnail = creator.imageDataEntity(data: data, size: thumbnail.size)
                }
            }

            if spec.hasData {
                // The pager decodes images, everything else only needs any data to count as downloaded
                let data = spec.hue.flatMap {
                    makeImage(hue: $0, size: imageSize).jpegData(compressionQuality: Configuration.jpegQuality)
                } ?? Data(spec.fileName.utf8)
                message.data = creator.fileDataEntity(data: data)
            }

            return message
        }

        private static func aspectFitting(_ size: CGSize, in boundingSize: CGSize) -> CGSize {
            let scale = min(boundingSize.width / size.width, boundingSize.height / size.height)
            return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        }

        /// Diagonal gradient with a photo symbol in the center
        private static func makeImage(hue: CGFloat, size: CGSize) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true

            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                let endHue = (hue + 0.12).truncatingRemainder(dividingBy: 1)
                let colors = [
                    UIColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1).cgColor,
                    UIColor(hue: endHue, saturation: 0.8, brightness: 0.6, alpha: 1).cgColor,
                ]
                if let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
                    context.cgContext.drawLinearGradient(
                        gradient,
                        start: .zero,
                        end: CGPoint(x: size.width, y: size.height),
                        options: []
                    )
                }

                let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: min(size.width, size.height) / 4)
                if let symbol = UIImage(systemName: "photo", withConfiguration: symbolConfiguration)?
                    .withTintColor(.white.withAlphaComponent(0.8), renderingMode: .alwaysOriginal) {
                    symbol.draw(at: CGPoint(
                        x: (size.width - symbol.size.width) / 2,
                        y: (size.height - symbol.size.height) / 2
                    ))
                }
            }
        }
    }

    // MARK: - Cells view controller

    /// Shows one cell per sample, below a header with the title of the sample
    final class MediaBrowserPreviewCellsViewController<Cell: UICollectionViewCell>: UICollectionViewController {

        typealias Sample = MediaBrowserPreviewData.Sample

        // MARK: - Private properties

        private let samples: [Sample]
        private let cellRegistration: UICollectionView.CellRegistration<Cell, Sample>
        private let headerRegistration: UICollectionView.SupplementaryRegistration<UICollectionViewListCell>

        // MARK: - Lifecycle

        /// - Parameters:
        ///   - samples: One cell is shown per sample
        ///   - itemSize: Size of the cells, `nil` for full width list rows
        ///   - configure: Configures the cell for the sample
        init(
            samples: [Sample],
            itemSize: CGSize? = nil,
            configure: @escaping (Cell, Sample) -> Void
        ) {
            self.samples = samples
            self.cellRegistration = UICollectionView.CellRegistration { cell, _, sample in
                configure(cell, sample)
            }
            self.headerRegistration = UICollectionView.SupplementaryRegistration(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { header, _, indexPath in
                var content = UIListContentConfiguration.plainHeader()
                content.text = samples[indexPath.section].title
                header.contentConfiguration = content
                header.backgroundConfiguration = .listPlainHeaderFooter()
            }

            super.init(collectionViewLayout: Self.layout(itemSize: itemSize))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        // MARK: - Layout

        private static func layout(itemSize: CGSize?) -> UICollectionViewLayout {
            guard let itemSize else {
                var listConfiguration = UICollectionLayoutListConfiguration(appearance: .plain)
                listConfiguration.headerMode = .supplementary
                return UICollectionViewCompositionalLayout.list(using: listConfiguration)
            }

            let size = NSCollectionLayoutSize(
                widthDimension: .absolute(itemSize.width),
                heightDimension: .absolute(itemSize.height)
            )
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: size,
                subitems: [NSCollectionLayoutItem(layoutSize: size)]
            )
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16)
            section.boundarySupplementaryItems = [
                NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: NSCollectionLayoutSize(
                        widthDimension: .fractionalWidth(1),
                        heightDimension: .estimated(40)
                    ),
                    elementKind: UICollectionView.elementKindSectionHeader,
                    alignment: .top
                ),
            ]
            return UICollectionViewCompositionalLayout(section: section)
        }

        // MARK: - UICollectionViewDataSource

        override func numberOfSections(in collectionView: UICollectionView) -> Int {
            samples.count
        }

        override func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            1
        }

        override func collectionView(
            _ collectionView: UICollectionView,
            cellForItemAt indexPath: IndexPath
        ) -> UICollectionViewCell {
            collectionView.dequeueConfiguredReusableCell(
                using: cellRegistration,
                for: indexPath,
                item: samples[indexPath.section]
            )
        }

        override func collectionView(
            _ collectionView: UICollectionView,
            viewForSupplementaryElementOfKind kind: String,
            at indexPath: IndexPath
        ) -> UICollectionReusableView {
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

#endif
