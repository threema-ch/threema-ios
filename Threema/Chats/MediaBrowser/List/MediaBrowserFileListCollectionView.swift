import Foundation

/// `UICollectionView` list showing files, grouped by month like the media grid
final class MediaBrowserFileListCollectionView: UICollectionView, UICollectionViewDelegate, MediaBrowserSelectableView {

    // MARK: - Layout

    static var layout: UICollectionViewCompositionalLayout {
        var listConfiguration = UICollectionLayoutListConfiguration(appearance: .plain)
        listConfiguration.headerMode = .supplementary
        listConfiguration.headerTopPadding = 0

        // Number of files below the last section
        let footer = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(50)),
            elementKind: UICollectionView.elementKindSectionFooter,
            alignment: .bottom
        )
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.boundarySupplementaryItems = [footer]

        return UICollectionViewCompositionalLayout(
            sectionProvider: { _, layoutEnvironment in
                let section = NSCollectionLayoutSection.list(
                    using: listConfiguration,
                    layoutEnvironment: layoutEnvironment
                )
                // Month of the section, stays visible at the top while scrolling through it
                for header in section.boundarySupplementaryItems {
                    header.pinToVisibleBounds = true
                    header.zIndex = 1
                }
                return section
            },
            configuration: configuration
        )
    }

    // MARK: - Public properties

    var allSelected: Bool {
        selectedCount == totalCount
    }

    var selectedCount: Int {
        indexPathsForSelectedItems?.count ?? 0
    }

    var totalCount: Int {
        filesManager.allObjectIDs.count
    }

    var selectedObjectIDs: [NSManagedObjectID] {
        indexPathsForSelectedItems?.compactMap { fileListDataSource.itemIdentifier(for: $0) } ?? []
    }

    // MARK: - Private properties

    private let filesManager: MediaBrowserItemManager
    private weak var tapDelegate: (any MediaBrowserTapDelegate)?

    private lazy var fileListDataSource = MediaBrowserMonthDataSource(
        itemManager: filesManager,
        collectionView: self,
        cellProvider: cellProvider
    )

    private lazy var cellProvider: MediaBrowserMonthDataSource.CellProvider = { [weak self] collectionView, indexPath, itemIdentifier in

        guard let self else {
            return nil
        }

        guard let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MediaBrowserFileListCollectionViewCell.reuseIdentifier,
            for: indexPath
        ) as? MediaBrowserFileListCollectionViewCell else {
            return nil
        }

        cell.fileMessage = filesManager.message(for: itemIdentifier, as: FileMessage.self)

        return cell
    }

    // MARK: - Lifecycle

    init(
        filesManager: MediaBrowserItemManager,
        tapDelegate: (any MediaBrowserTapDelegate)?
    ) {
        self.filesManager = filesManager
        self.tapDelegate = tapDelegate

        super.init(frame: .zero, collectionViewLayout: MediaBrowserFileListCollectionView.layout)
        delegate = self

        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Configure

    private func configure() {
        registerCell(MediaBrowserFileListCollectionViewCell.self)
        if #available(iOS 26.0, *) {
            topEdgeEffect.style = .hard
        }
        // Selection is the editing mode of the list, which shows the checkmarks
        allowsMultipleSelectionDuringEditing = true
        dataSource = fileListDataSource
        filesManager.register(delegate: fileListDataSource)
    }

    // MARK: - Selection

    func startSelection() {
        isEditing = true
    }

    func cancelSelection() {
        deselectAll()
        isEditing = false
    }

    func selectAll() {
        for section in 0..<numberOfSections {
            for item in 0..<numberOfItems(inSection: section) {
                selectItem(at: IndexPath(item: item, section: section), animated: false, scrollPosition: [])
            }
        }
    }

    func deselectAll() {
        for indexPath in indexPathsForSelectedItems ?? [] {
            deselectItem(at: indexPath, animated: false)
        }
    }

    // MARK: - UICollectionViewDelegate

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard !isEditing else {
            tapDelegate?.selectionChanged()
            return
        }

        deselectItem(at: indexPath, animated: true)

        guard let objectID = fileListDataSource.itemIdentifier(for: indexPath) else {
            return
        }
        tapDelegate?.didTap(message: objectID)
    }

    func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        if isEditing {
            tapDelegate?.selectionChanged()
        }
    }
}

// MARK: - Preview

#if DEBUG

    #Preview {
        let previewData = MediaBrowserPreviewData()
        return MediaBrowserPreviewData.navigationController(
            embedding: MediaBrowserFileListCollectionView(
                filesManager: previewData.makeItemManager(kind: .files),
                tapDelegate: nil
            )
        )
    }

#endif
