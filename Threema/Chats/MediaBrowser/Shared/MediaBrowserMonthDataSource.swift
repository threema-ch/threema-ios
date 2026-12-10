import Foundation
import ThreemaMacros

/// Media or files grouped by month, each section is identified by the first day of its month
///
/// Used by the media grid and the files list.
final class MediaBrowserMonthDataSource: UICollectionViewDiffableDataSource<Date, NSManagedObjectID>,
    MediaBrowserItemManagerDelegate {

    // MARK: - Private properties

    private let itemManager: MediaBrowserItemManager
    private weak var collectionView: UICollectionView?

    // MARK: - Lifecycle
    
    init(
        itemManager: MediaBrowserItemManager,
        collectionView: UICollectionView,
        cellProvider: @escaping CellProvider
    ) {
        self.itemManager = itemManager
        self.collectionView = collectionView
        
        super.init(collectionView: collectionView, cellProvider: cellProvider)

        // The system header of plain lists, its background matches the navigation bar. Set explicitly, the grid is
        // no list layout.
        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.plainHeader()
            content.text = self?.monthTitle(for: indexPath.section)
            header.contentConfiguration = content
            header.backgroundConfiguration = .listPlainHeaderFooter()
        }
        let footerRegistration = UICollectionView.SupplementaryRegistration<MediaBrowserCountFooterView>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] footer, _, _ in
            footer.text = self?.footerText
        }
        supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionFooter
                ? collectionView.dequeueConfiguredReusableSupplementary(using: footerRegistration, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    
        configureData()
    }
    
    // MARK: - Configuration
    
    private func configureData() {
        applySnapshot(for: itemManager.allObjectIDs, reloadIDs: [], reconfigureIDs: [], animated: false)
    }
    
    // MARK: - Helpers

    private func monthTitle(for section: Int) -> String? {
        sectionIdentifier(for: section).map(DateFormatter.relativeMonth(for:))
    }

    /// Number of media or files
    private var footerText: String {
        switch itemManager.kind {
        case .media:
            String.localizedStringWithFormat(
                #localize("media_browser_footer_label_media"),
                itemManager.allObjectIDs.count
            )
        case .files:
            String.localizedStringWithFormat(
                #localize("media_browser_footer_label_files"),
                itemManager.allObjectIDs.count
            )
        }
    }

    // MARK: - MediaBrowserItemManagerDelegate

    func itemsChanged(
        _ source: MediaBrowserItemManager,
        didUpdateObjectIDs objectIDs: [NSManagedObjectID],
        reloadIDs: [NSManagedObjectID],
        reconfigureIDs: [NSManagedObjectID]
    ) {
        applySnapshot(for: objectIDs, reloadIDs: reloadIDs, reconfigureIDs: reconfigureIDs, animated: true)
    }

    // MARK: - Private

    private func applySnapshot(
        for objectIDs: [NSManagedObjectID],
        reloadIDs: [NSManagedObjectID],
        reconfigureIDs: [NSManagedObjectID],
        animated: Bool
    ) {
        var snapshot = NSDiffableDataSourceSnapshot<Date, NSManagedObjectID>()

        // The items are sorted by date, so all items of a month follow each other
        var month: Date?
        var monthObjectIDs = [NSManagedObjectID]()
        for objectID in objectIDs {
            let itemMonth = itemManager.date(for: objectID)
                .flatMap { Calendar.current.dateInterval(of: .month, for: $0)?.start }
                ?? month
                ?? .distantPast

            if itemMonth != month, let month {
                snapshot.appendSections([month])
                snapshot.appendItems(monthObjectIDs, toSection: month)
                monthObjectIDs.removeAll()
            }
            month = itemMonth
            monthObjectIDs.append(objectID)
        }
        if let month {
            snapshot.appendSections([month])
            snapshot.appendItems(monthObjectIDs, toSection: month)
        }

        snapshot.reconfigureItems(reconfigureIDs + reloadIDs)
       
        apply(snapshot, animatingDifferences: animated) { [weak self] in
            self?.updateFooter()
        }
    }

    /// The footer is not reconfigured with the items, so its count is updated here
    private func updateFooter() {
        for case let footer as MediaBrowserCountFooterView in collectionView?.visibleSupplementaryViews(
            ofKind: UICollectionView.elementKindSectionFooter
        ) ?? [] {
            footer.text = footerText
        }
    }
}
