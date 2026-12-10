import CocoaLumberjackSwift
import CoreData
import Foundation

protocol CallTrackerProtocol: AnyObject {
    /// Record a call message this device sent, received or saw reflected. Returns immediately.
    ///
    /// - Parameter fallbackContactIdentity: Call partner if the message does not carry one
    func record(
        _ message: any VoIPCallMessageProtocol,
        origin: CallRecord.Origin,
        fallbackContactIdentity: String?
    )

    /// Call `completion` once everything recorded so far is saved, for processes that may end right after (NSE)
    func waitUntilIdle(_ completion: @escaping () -> Void)

    /// The chat server has delivered every message it holds for this device
    func chatQueueDry()

    /// The mediator has delivered every reflected message it holds for this device
    func reflectionQueueDry()

    /// Calls that have not ended yet, oldest first
    func ongoingCalls() -> [CallTracker.OngoingCall]
}

extension CallTrackerProtocol {
    func record(_ message: any VoIPCallMessageProtocol, origin: CallRecord.Origin) {
        record(message, origin: origin, fallbackContactIdentity: nil)
    }
}

public protocol CallTrackerDelegate: AnyObject {
    /// A call system message was saved. Called on the tracker's queue.
    func callTracker(didSave savedMessage: CallTracker.SavedSystemMessage)
}

/// Serial queue of the tracker
protocol CallTrackerScheduler {
    func async(_ block: @escaping () -> Void)

    func schedule(at date: Date, _ block: @escaping () -> Void)
}

/// Keeps track of every 1:1 call of this user, on this or on a linked device, and writes the system message of each
/// call when it ends
///
/// Fed with every call message this device sends, receives or sees reflected, also of calls not running here. It never
/// calls `VoIPCallService`. The facts of each call are kept in `CallEntity`, see `CallRecord`. A call that never gets a
/// terminal message is expired once this device has received every pending message.
public final class CallTracker: NSObject, CallTrackerProtocol {

    struct OngoingCall {
        let callID: UInt32
        let contactIdentity: String
        let record: CallRecord
    }

    public struct SavedSystemMessage {
        public let callID: UInt32
        public let contactIdentity: String
        public let systemMessageObjectID: NSManagedObjectID
        public let conversationObjectID: NSManagedObjectID
        public let isUnread: Bool
    }

    /// Created on first use, which must be after the database is ready
    public static let shared = CallTracker()

    public weak var delegate: CallTrackerDelegate?

    private let entityManager: EntityManager
    private let writer: CallSystemMessageWriterProtocol
    private let scheduler: CallTrackerScheduler
    private let userSettings: UserSettingsProtocol
    private let serverConnector: ServerConnectorProtocol
    /// Current time, injected so tests can control it
    private let now: () -> Date

    // Only accessed on the scheduler's queue
    private var isChatQueueDry = false
    private var isReflectionQueueDry = false

    // MARK: - Lifecycle

    override private init() {
        let persistenceManager = PersistenceManager(
            appGroupID: AppGroup.groupID(),
            userDefaults: AppGroup.userDefaults(),
            remoteSecretManager: RemoteSecretProvider.remoteSecretManager
        )
        let entityManager = persistenceManager.backgroundEntityManager

        self.entityManager = entityManager
        self.writer = CallSystemMessageWriter(entityManager: entityManager)
        self.scheduler = DispatchQueueCallTrackerScheduler()
        self.userSettings = UserSettings.shared()
        self.serverConnector = ServerConnector.shared()
        self.now = { .now }
        super.init()

        serverConnector.registerConnectionStateDelegate(delegate: self)
    }

    #if DEBUG
        /// - Parameters:
        ///   - entityManager: Entity manager of the tracker's own background context
        ///   - writer: Writes system messages, on `entityManager`
        ///   - scheduler: Serial queue the tracker runs on
        ///   - userSettings: Whether multi-device is enabled, then reflected messages are waited for before expiring
        ///     calls
        ///   - serverConnector: Whether this device is the multi-device leader, the only one receiving the chat
        ///     server's queue
        ///   - now: Current time
        init(
            entityManager: EntityManager,
            writer: CallSystemMessageWriterProtocol,
            scheduler: CallTrackerScheduler,
            userSettings: UserSettingsProtocol,
            serverConnector: ServerConnectorProtocol,
            now: @escaping () -> Date
        ) {
            self.entityManager = entityManager
            self.writer = writer
            self.scheduler = scheduler
            self.userSettings = userSettings
            self.serverConnector = serverConnector
            self.now = now
            super.init()
        }
    #endif

    // MARK: - CallTrackerProtocol

    public func record(
        _ message: any VoIPCallMessageProtocol,
        origin: CallRecord.Origin,
        fallbackContactIdentity: String? = nil
    ) {
        guard let event = CallRecord.Event(message) else {
            return
        }

        let callID = message.callID.callID
        guard let contactIdentity = message.contactIdentity ?? fallbackContactIdentity else {
            DDLogError("[Call:Tracker] [cid=\(callID)]: \(event) from \(origin) without contact identity, dropped")
            return
        }
        // The sender's creation time, so that a device receiving the whole call at once after being offline still
        // gets the real duration. Our own messages have no date.
        let date = message.date ?? now()

        scheduler.async { [self] in
            apply(event, from: origin, at: date, callID: callID, contactIdentity: contactIdentity)
        }
    }

    public func waitUntilIdle(_ completion: @escaping () -> Void) {
        scheduler.async(completion)
    }

    public func chatQueueDry() {
        scheduler.async { [self] in
            isChatQueueDry = true
            expireOverdueCalls()
        }
    }

    public func reflectionQueueDry() {
        scheduler.async { [self] in
            isReflectionQueueDry = true
            expireOverdueCalls()
        }
    }

    /// Remove calls first seen more than two weeks ago
    public func removeCallsOlderThanTwoWeeks() {
        scheduler.async { [self] in
            entityManager.performAndWaitSave {
                self.entityManager.entityDestroyer.deleteMissedCallsCacheOlderThanTwoWeeks()
            }
        }
    }

    func ongoingCalls() -> [OngoingCall] {
        entityManager.performAndWait {
            (self.entityManager.entityFetcher.callEntities() ?? []).compactMap { entity -> OngoingCall? in
                let record = entity.callRecord
                
                guard !record.isClosed,
                      let callID = entity.callID?.uint32Value,
                      let contactIdentity = entity.contact?.identity else {
                    return nil
                }
                
                return OngoingCall(callID: callID, contactIdentity: contactIdentity, record: record)
            }
        }
    }

    // MARK: - Private

    /// With multi-device only the leader gets the chat server's queue, every other device gets all messages reflected
    private var isCaughtUp: Bool {
        guard userSettings.enableMultiDevice else {
            return isChatQueueDry
        }
        return isReflectionQueueDry && (isChatQueueDry || !serverConnector.isRolePromotedToLeader)
    }

    private func apply(
        _ event: CallRecord.Event,
        from origin: CallRecord.Origin,
        at date: Date,
        callID: UInt32,
        contactIdentity: String
    ) {
        // The system message is written in the same save as the outcome, so a redelivered message finds the record
        // closed and writes nothing
        let result: (change: CallRecord.Change, record: CallRecord, written: CallSystemMessageWriter.WrittenMessage?)? = entityManager.performAndWaitSave {
            guard let contact = self.entityManager.entityFetcher.contactEntity(for: contactIdentity) else {
                return nil
            }

            let entity = self.fetchOrCreateCallEntity(callID: callID, contact: contact)
            var record = entity.callRecord
            let change = record.apply(event, from: origin, at: date)
            entity.update(from: record)

            var written: CallSystemMessageWriter.WrittenMessage?
            if case let .closed(closure) = change {
                written = self.writer.writeSystemMessage(
                    for: closure,
                    initiator: record.initiator,
                    contactIdentity: contactIdentity
                )
            }

            return (change, record, written)
        }

        guard let result else {
            DDLogError("[Call:Tracker] [cid=\(callID)]: \(event) from \(origin) for unknown contact, dropped")
            return
        }

        DDLogNotice(
            "[Call:Tracker] [cid=\(callID)]: \(event) from \(origin): \(result.change), state \(result.record.state)"
        )

        if let written = result.written {
            notifyDelegate(about: written, callID: callID, contactIdentity: contactIdentity)
        }

        if let expiresAt = result.record.expiresAt {
            scheduler.schedule(at: expiresAt) { [weak self] in
                self?.expireOverdueCalls()
            }
        }
    }

    private func expireOverdueCalls() {
        guard isCaughtUp else {
            return
        }

        let now = self.now()
        var expired = [(callID: UInt32, contactIdentity: String, written: CallSystemMessageWriter.WrittenMessage?)]()

        entityManager.performAndWaitSave {
            for entity in self.entityManager.entityFetcher.callEntities() ?? [] {
                var record = entity.callRecord
                guard case let .closed(closure) = record.expire(now: now) else {
                    continue
                }
                
                entity.update(from: record)

                guard let callID = entity.callID?.uint32Value, let contactIdentity = entity.contact?.identity else {
                    continue
                }
                
                let written = self.writer.writeSystemMessage(
                    for: closure,
                    initiator: record.initiator,
                    contactIdentity: contactIdentity
                )
                
                expired.append((callID, contactIdentity, written))
            }
        }

        for call in expired {
            DDLogNotice("[Call:Tracker] [cid=\(call.callID)]: Expired")
            if let written = call.written {
                notifyDelegate(about: written, callID: call.callID, contactIdentity: call.contactIdentity)
            }
        }
    }

    /// Must be called inside a perform block of `entityManager`
    private func fetchOrCreateCallEntity(callID: UInt32, contact: ContactEntity) -> CallEntity {
        if let entity = entityManager.entityFetcher.callEntities(with: contact.identity, and: callID)?.first {
            return entity
        }

        let entity = entityManager.entityCreator.callEntity(contactEntity: contact)
        entity.callID = NSNumber(value: callID)
        return entity
    }

    private func notifyDelegate(
        about written: CallSystemMessageWriter.WrittenMessage,
        callID: UInt32,
        contactIdentity: String
    ) {
        delegate?.callTracker(didSave: SavedSystemMessage(
            callID: callID,
            contactIdentity: contactIdentity,
            systemMessageObjectID: written.systemMessageObjectID,
            conversationObjectID: written.conversationObjectID,
            isUnread: written.isUnread
        ))
    }
}

// MARK: - ConnectionStateDelegate

extension CallTracker: ConnectionStateDelegate {
    /// Messages may be pending again after any disconnect, the next queue-dry signal follows the next login
    public func changed(connectionState state: ConnectionState) {
        guard state != .loggedIn else {
            return
        }

        scheduler.async { [self] in
            isChatQueueDry = false
            isReflectionQueueDry = false
        }
    }
}

final class DispatchQueueCallTrackerScheduler: CallTrackerScheduler {
    private let queue = DispatchQueue(label: "ch.threema.CallTracker")

    func async(_ block: @escaping () -> Void) {
        queue.async(execute: block)
    }

    func schedule(at date: Date, _ block: @escaping () -> Void) {
        // Wall clock, so the deadline also holds after the device slept
        queue.asyncAfter(wallDeadline: .now() + max(0, date.timeIntervalSinceNow), execute: block)
    }
}
