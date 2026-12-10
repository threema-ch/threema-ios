import Combine
import CoreData
import GroupCalls
import ThreemaEssentials
import ThreemaFramework
import UIKit

final class ConversationListDiffableDataSource:
    UICollectionViewDiffableDataSource<String, NSManagedObjectID> {

    var didApplySnapshot: ((_ count: Int) -> Void)?

    private weak var collectionView: UICollectionView?
    private let provider: any ConversationListProviding
    private let businessInjector: any BusinessInjectorProtocol
    private let globalGroupCallManager: GlobalGroupCallManagerSingleton
    private let isAppInBackground: () -> Bool
    private var snapshotSubscription: AnyCancellable?

    private var groupCallStates: [NSManagedObjectID: GroupCallCellState] = [:]

    var isApplicationPaused = false {
        didSet {
            guard !isApplicationPaused else {
                return
            }
            if let pendingSnapshot {
                self.pendingSnapshot = nil
                applyNow(pendingSnapshot)
            }
            if !pendingReconfiguredItems.isEmpty {
                let ids = Array(pendingReconfiguredItems)
                pendingReconfiguredItems.removeAll()
                reconfigureItems(ids)
            }
        }
    }

    private var pendingSnapshot: ConversationListSnapshot?
    private var pendingReconfiguredItems = Set<NSManagedObjectID>()

    // MARK: - Notification observers

    private var draftObserver: Any?
    private var pushSettingObserver: Any?
    private var contentSizeObserver: Any?
    private var themeObserver: Any?
    private var groupCallSubscription: AnyCancellable?

    // MARK: - Notification names (from Constants.h)

    private enum Notifications {
        static let draftChanged = NSNotification.Name(rawValue: kNotificationUpdateDraftForCell)
        static let pushSettingChanged = NSNotification.Name(rawValue: kNotificationChangedPushSetting)
        static let colorThemeChanged = NSNotification.Name(rawValue: kNotificationColorThemeChanged)
        static let conversationKey = kKeyConversation
    }

    // MARK: - Lifecycle

    init(
        collectionView: UICollectionView,
        provider: any ConversationListProviding,
        businessInjector: any BusinessInjectorProtocol,
        globalGroupCallManager: GlobalGroupCallManagerSingleton,
        isAppInBackground: @escaping () -> Bool,
        cellRegistration: UICollectionView.CellRegistration<ConversationListCell, NSManagedObjectID>
    ) {
        self.collectionView = collectionView
        self.provider = provider
        self.businessInjector = businessInjector
        self.globalGroupCallManager = globalGroupCallManager
        self.isAppInBackground = isAppInBackground
        super.init(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(
                using: cellRegistration, for: indexPath, item: id
            )
        }

        setupGroupCallSubscription()
        setupNotificationObservers()
    }

    deinit {
        [
            draftObserver,
            pushSettingObserver,
            contentSizeObserver,
            themeObserver
        ]
        .compactMap(\.self)
        .forEach(NotificationCenter.default.removeObserver(_:))
    }

    // MARK: - Snapshot application

    /// Applies the provider's snapshots, starting with the current one. Call it once `supplementaryViewProvider` and
    /// `didApplySnapshot` are set.
    func start() {
        guard snapshotSubscription == nil else {
            return
        }

        snapshotSubscription = provider.currentSnapshot
            .sink { [weak self] snapshot in
                self?.apply(snapshot)
            }
    }

    private func apply(_ snapshot: ConversationListSnapshot) {
        guard !isApplicationPaused else {
            // A later snapshot replaces this one, so its reconfigured items are kept separately
            pendingSnapshot = snapshot
            pendingReconfiguredItems.formUnion(snapshot.reconfiguredItemIdentifiers)
            return
        }
        applyNow(snapshot)
    }

    private func applyNow(_ snapshot: ConversationListSnapshot) {
        // Animating a reconfiguration animates the layout changes inside the row, e.g. the icons slide in
        let animated = collectionView?.window != nil
            && !isAppInBackground()
            && Self.changesItemsOrSections(from: self.snapshot(), to: snapshot)
        apply(snapshot, animatingDifferences: animated) { [weak self] in
            self?.didApplySnapshot?(snapshot.numberOfItems)
        }
    }

    private static func changesItemsOrSections(
        from current: ConversationListSnapshot,
        to new: ConversationListSnapshot
    ) -> Bool {
        current.sectionIdentifiers != new.sectionIdentifiers || current.itemIdentifiers != new.itemIdentifiers
    }

    // MARK: - Reconfigure without reordering

    /// Includes rows that are prefetched but not yet visible, which would otherwise keep their outdated content
    func reconfigureAllItems() {
        let ids = snapshot().itemIdentifiers
        guard !ids.isEmpty else {
            return
        }
        reconfigureItems(ids)
    }

    func reconfigureItems(_ ids: [NSManagedObjectID]) {
        guard !isApplicationPaused else {
            pendingReconfiguredItems.formUnion(ids)
            return
        }
        var snapshot = snapshot()
        let currentIDs = Set(snapshot.itemIdentifiers)
        let listedIDs = ids.filter(currentIDs.contains)
        guard !listedIDs.isEmpty else {
            return
        }
        snapshot.reconfigureItems(listedIDs)
        apply(snapshot, animatingDifferences: false)
    }

    // MARK: - Group-call observation
    
    func groupCallState(for id: NSManagedObjectID) -> GroupCallCellState? {
        groupCallStates[id]
    }

    private func setupGroupCallSubscription() {
        guard businessInjector.settingsStore.enableThreemaGroupCalls else {
            return
        }

        groupCallSubscription = globalGroupCallManager
            .globalGroupCallObserver.publisher.pub
            .receive(on: DispatchQueue.main)
            .sink { [weak self] update in
                self?.handleGroupCallUpdate(update)
            }

        // The publisher does not replay, so a call that is already running is only known from its last update
        Task { @MainActor [weak self, globalGroupCallManager] in
            guard let update = await globalGroupCallManager.globalGroupCallObserver.getCurrentItem() else {
                return
            }
            self?.handleGroupCallUpdate(update)
        }
    }

    private func handleGroupCallUpdate(_ update: GroupCallBannerButtonUpdate) {
        // Kept for rows that are not in the list yet, as the state is read when a row is configured
        guard let objectID = conversationObjectID(for: update.groupIdentity) else {
            return
        }

        if update.hideComponent {
            groupCallStates.removeValue(forKey: objectID)
        }
        else {
            groupCallStates[objectID] = .active(isJoined: update.joinState == .joined)
        }

        reconfigureItems([objectID])
    }

    // MARK: - Conversation lookup

    private func conversationObjectID(for groupIdentity: GroupIdentity) -> NSManagedObjectID? {
        let entityManager = businessInjector.entityManager
        return entityManager.performAndWait {
            entityManager.entityFetcher.conversationEntity(
                for: groupIdentity,
                myIdentity: self.businessInjector.myIdentityStore.identity
            )?.objectID
        }
    }

    private func conversationObjectID(for pushSetting: PushSetting) -> NSManagedObjectID? {
        if let groupIdentity = pushSetting.groupIdentity {
            return conversationObjectID(for: groupIdentity)
        }

        guard let identity = pushSetting.identity else {
            return nil
        }

        let entityManager = businessInjector.entityManager
        return entityManager.performAndWait {
            entityManager.entityFetcher.conversationEntity(for: identity.rawValue)?.objectID
        }
    }
}

// MARK: - Notification observers

extension ConversationListDiffableDataSource {

    private func setupNotificationObservers() {
        draftObserver = NotificationCenter.default.addObserver(
            forName: Notifications.draftChanged,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let conversation = notification.userInfo?[Notifications.conversationKey] as? ConversationEntity else {
                return
            }
            self.reconfigureItems([conversation.objectID])
        }

        pushSettingObserver = NotificationCenter.default.addObserver(
            forName: Notifications.pushSettingChanged,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else {
                return
            }
            guard let pushSetting = notification.object as? PushSetting else {
                reconfigureAllItems()
                return
            }
            // A conversation that does not exist has no row to update
            guard let objectID = conversationObjectID(for: pushSetting) else {
                return
            }
            reconfigureItems([objectID])
        }

        contentSizeObserver = NotificationCenter.default.addObserver(
            forName: UIContentSizeCategory.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reconfigureAllItems()
        }

        themeObserver = NotificationCenter.default.addObserver(
            forName: Notifications.colorThemeChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reconfigureAllItems()
        }
    }
}
