import CocoaLumberjackSwift
import Combine
import CoreData
import Foundation
import ThreemaFramework
import UIKit

typealias ConversationListSnapshot = NSDiffableDataSourceSnapshot<String, NSManagedObjectID>

protocol ConversationListProviding: AnyObject {
    var currentSnapshot: AnyPublisher<ConversationListSnapshot, Never> { get }
    func conversation(for id: NSManagedObjectID) -> ConversationEntity?
    func performFetch()
}

/// Fetches the conversations of a list and publishes them as snapshots
final class ConversationListProvider: NSObject, ConversationListProviding,
    NSFetchedResultsControllerDelegate {

    var currentSnapshot: AnyPublisher<ConversationListSnapshot, Never> {
        snapshotSubject.eraseToAnyPublisher()
    }

    private let snapshotSubject = CurrentValueSubject<ConversationListSnapshot, Never>(.init())
    private let entityManager: EntityManager
    private let userSettings: any UserSettingsProtocol
    private let archived: Bool
    private let fetchedResultsController: NSFetchedResultsController<NSFetchRequestResult>

    private var observers = [any NSObjectProtocol]()
    private var isObservingBlockList = false

    // MARK: - Lifecycle

    init(
        archived: Bool,
        hidePrivateChats: Bool,
        entityManager: EntityManager,
        userSettings: any UserSettingsProtocol
    ) {
        self.entityManager = entityManager
        self.userSettings = userSettings
        self.archived = archived
        self.fetchedResultsController = entityManager.entityFetcher
            .conversationListResultController(archived: archived, hidePrivateChats: hidePrivateChats)
        super.init()
        fetchedResultsController.delegate = self
        performFetch()
        addNotificationObservers()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver(_:))
        if isObservingBlockList, let userSettings = userSettings as? NSObject {
            userSettings.removeObserver(self, forKeyPath: Self.blockListKeyPath)
        }
    }

    // MARK: - Fetching

    func conversation(for id: NSManagedObjectID) -> ConversationEntity? {
        entityManager.entityFetcher.existingObject(with: id) as? ConversationEntity
    }

    func performFetch() {
        do {
            try fetchedResultsController.performFetch()
        }
        catch {
            DDLogError("[ConversationList] performFetch failed: \(error)")
        }
    }

    private func updatePredicate() {
        let predicate = entityManager.entityFetcher.conversationListPredicate(
            archived: archived,
            hidePrivateChats: userSettings.hidePrivateChats
        )
        guard fetchedResultsController.fetchRequest.predicate != predicate else {
            return
        }
        fetchedResultsController.fetchRequest.predicate = predicate
        performFetch()
    }

    // MARK: - Notification observers

    private func addNotificationObservers() {
        // Refetching while a save is still being processed would re-enter Core Data
        observe(UIApplication.willEnterForegroundNotification) { [weak self] _ in
            DispatchQueue.main.async {
                self?.performFetch()
            }
        }

        observe(DatabaseContext.changedManagedObjects) { [weak self] notification in
            guard let refreshedObjectIDs = notification
                .userInfo?[DatabaseContext.refreshedObjectIDsKey] as? Set<NSManagedObjectID>,
                refreshedObjectIDs.contains(where: { $0.entity == ConversationEntity.entity() }) else {
                return
            }

            DispatchQueue.main.async {
                self?.performFetch()
            }
        }

        // Names change without the fetched results controller noticing
        observe(Notification.Name(kNotificationBlockedContact)) { [weak self] _ in
            self?.performFetch()
            self?.reconfigureAll()
        }

        observe(Notification.Name(kNotificationAddressbookSyncronized)) { [weak self] _ in
            self?.performFetch()
            self?.reconfigureAll()
        }

        observe(Notification.Name(kNotificationChangedHidePrivateChat)) { [weak self] _ in
            self?.updatePredicate()
        }

        // Relative dates ("today" shows the time only) are only correct for the day they were mapped on
        observe(UIApplication.significantTimeChangeNotification) { [weak self] _ in
            self?.reconfigureAll()
        }

        // Synchronous, as the changed objects must be read on the queue of their context
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSManagedObjectContext.didChangeObjectsNotification,
                object: fetchedResultsController.managedObjectContext,
                queue: nil
            ) { [weak self] notification in
                self?.managedObjectContextObjectsDidChange(notification)
            }
        )

        if let userSettings = userSettings as? NSObject {
            userSettings.addObserver(self, forKeyPath: Self.blockListKeyPath, options: [], context: nil)
            isObservingBlockList = true
        }
    }

    private func observe(
        _ name: Notification.Name,
        using block: @escaping (Notification) -> Void
    ) {
        observers.append(
            NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main,
                using: block
            )
        )
    }

    // MARK: - Reconfiguration

    private static let blockListKeyPath = "blacklist"

    /// The blocked state is shown in the name, but is stored in the user settings instead of the contact
    override func observeValue(
        forKeyPath keyPath: String?,
        of object: Any?,
        change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        guard keyPath == Self.blockListKeyPath else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
            return
        }

        if Thread.isMainThread {
            reconfigureAll()
        }
        else {
            DispatchQueue.main.async { [weak self] in
                self?.reconfigureAll()
            }
        }
    }

    /// The fetched results controller only reports changes of the conversations themselves, but the rows also show
    /// the state and content of the last message
    private func managedObjectContextObjectsDidChange(_ notification: Notification) {
        let changedObjects = [NSUpdatedObjectsKey, NSRefreshedObjectsKey]
            .compactMap { notification.userInfo?[$0] as? Set<NSManagedObject> }
            .joined()

        let conversationIDs = Set(
            changedObjects.compactMap { object -> NSManagedObjectID? in
                guard let message = object as? BaseMessageEntity,
                      !message.isDeleted,
                      let conversation = message.value(forKey: "conversation") as? ConversationEntity,
                      conversation.lastMessage?.objectID == message.objectID else {
                    return nil
                }
                return conversation.objectID
            }
        )

        guard !conversationIDs.isEmpty else {
            return
        }

        if Thread.isMainThread {
            reconfigure(conversationIDs)
        }
        else {
            DispatchQueue.main.async { [weak self] in
                self?.reconfigure(conversationIDs)
            }
        }
    }

    private func reconfigureAll() {
        reconfigure(Set(snapshotSubject.value.itemIdentifiers))
    }

    private func reconfigure(_ ids: Set<NSManagedObjectID>) {
        dispatchPrecondition(condition: .onQueue(.main))

        var snapshot = Self.snapshotWithoutChanges(of: snapshotSubject.value)
        let reconfiguredIDs = snapshot.itemIdentifiers.filter(ids.contains)
        guard !reconfiguredIDs.isEmpty else {
            return
        }

        snapshot.reconfigureItems(reconfiguredIDs)
        snapshotSubject.send(snapshot)
    }

    /// Copies sections and items only, so reconfigured items of an earlier snapshot are not reconfigured again
    private static func snapshotWithoutChanges(of snapshot: ConversationListSnapshot) -> ConversationListSnapshot {
        var copy = ConversationListSnapshot()
        copy.appendSections(snapshot.sectionIdentifiers)
        for section in snapshot.sectionIdentifiers {
            copy.appendItems(snapshot.itemIdentifiers(inSection: section), toSection: section)
        }
        return copy
    }

    // MARK: - NSFetchedResultsControllerDelegate

    func controller(
        _ controller: NSFetchedResultsController<any NSFetchRequestResult>,
        didChangeContentWith snapshot: NSDiffableDataSourceSnapshotReference
    ) {
        dispatchPrecondition(condition: .onQueue(.main))

        let referenceSnapshot = snapshot as ConversationListSnapshot

        // Reconfigure instead of reload changed rows: a reload dequeues a new cell, which resets the profile picture
        var rebuiltSnapshot = Self.snapshotWithoutChanges(of: referenceSnapshot)

        let changedItems = referenceSnapshot.reloadedItemIdentifiers
        if !changedItems.isEmpty {
            rebuiltSnapshot.reconfigureItems(changedItems)
        }

        snapshotSubject.send(rebuiltSnapshot)
    }
}
