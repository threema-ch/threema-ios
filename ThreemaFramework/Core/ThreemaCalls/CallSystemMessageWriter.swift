import CocoaLumberjackSwift
import CoreData
import Foundation

protocol CallSystemMessageWriterProtocol {
    /// Create the system message of a closed call, without saving it, so the caller saves it together with the outcome
    func writeSystemMessage(
        for closure: CallRecord.Closure,
        initiator: CallRecord.Initiator,
        contactIdentity: String
    ) -> CallSystemMessageWriter.WrittenMessage?
}

/// Writes the system message of a closed 1:1 call
///
/// Unarchiving and the unread messages count are left to the caller: both happen after the save, and differ between
/// app and Notification Extension.
final class CallSystemMessageWriter: CallSystemMessageWriterProtocol {

    /// Object IDs are permanent, so they stay valid after the caller's save and in other contexts
    struct WrittenMessage {
        let systemMessageObjectID: NSManagedObjectID
        let conversationObjectID: NSManagedObjectID
        let isUnread: Bool
    }

    private let entityManager: EntityManager
    private let isRunningForScreenshots: Bool

    // MARK: - Lifecycle
    
    init(
        entityManager: EntityManager,
        isRunningForScreenshots: Bool = ProcessInfoHelper.isRunningForScreenshots
    ) {
        self.entityManager = entityManager
        self.isRunningForScreenshots = isRunningForScreenshots
    }

    // MARK: - CallSystemMessageWriterProtocol

    /// Runs on the writer's entity manager, also when called inside one of its perform blocks
    func writeSystemMessage(
        for closure: CallRecord.Closure,
        initiator: CallRecord.Initiator,
        contactIdentity: String
    ) -> WrittenMessage? {
        guard !isRunningForScreenshots else {
            return nil
        }

        return entityManager.performAndWait {
            self.createSystemMessage(for: closure, initiator: initiator, contactIdentity: contactIdentity)
        }
    }

    // MARK: - Private

    private func createSystemMessage(
        for closure: CallRecord.Closure,
        initiator: CallRecord.Initiator,
        contactIdentity: String
    ) -> WrittenMessage? {
        guard let contact = entityManager.entityFetcher.contactEntity(for: contactIdentity),
              let conversation = entityManager.conversation(forContact: contact, createIfNotExisting: true) else {
            DDLogError("[Call:Tracker] Can't add call system message, contact or conversation not found")
            return nil
        }

        let type = Self.systemMessageType(for: closure.outcome, initiator: initiator)
        let isOwn = initiator == .me
        let isUnread = Self.unreadTypes.contains(type)

        let systemMessage = entityManager.entityCreator.systemMessageEntity(
            for: type,
            in: conversation,
            setLastUpdate: type == .callMissed
        )

        var callInfo: [String: Any] = [
            "DateString": DateFormatter.shortStyleTimeNoDate(closure.date),
            "CallInitiator": NSNumber(booleanLiteral: isOwn),
        ]
        
        if let duration = closure.duration, duration > 0 {
            // The `Int` variant, its format is parsed back by `SystemMessageEntity.callDuration()` consumers
            callInfo["CallTime"] = DateFormatter.timeFormatted(Int(duration.rounded()))
        }

        do {
            systemMessage.arg = try JSONSerialization.data(withJSONObject: callInfo, options: .prettyPrinted)
        }
        catch {
            DDLogError("[Call:Tracker] Can't serialize call info: \(error)")
        }

        systemMessage.isOwn = NSNumber(booleanLiteral: isOwn)
        systemMessage.forwardSecurityMode = NSNumber(value: Contact(contactEntity: contact).forwardSecurityMode.rawValue)

        if !isUnread {
            systemMessage.read = true
            systemMessage.readDate = .now
        }

        do {
            try systemMessage.managedObjectContext?.obtainPermanentIDs(for: [systemMessage, conversation])
        }
        catch {
            DDLogWarn("[Call:Tracker] Unable to obtain permanent IDs: \(error)")
        }

        return WrittenMessage(
            systemMessageObjectID: systemMessage.objectID,
            conversationObjectID: conversation.objectID,
            isUnread: isUnread
        )
    }

    // MARK: - Mapping

    static let unreadTypes: Set<SystemMessageEntity.SystemMessageEntityType> = [.callMissed, .callRejectedTimeout]

    /// A timeout or unknown reject of a call the peer placed is shown as missed
    static func systemMessageType(
        for outcome: CallRecord.Outcome,
        initiator: CallRecord.Initiator
    ) -> SystemMessageEntity.SystemMessageEntityType {
        switch outcome {
        case .ended:
            .callEnded
            
        case .missed:
            .callMissed
            
        case .rejected:
            .callRejected
            
        case .rejectedTimeout:
            initiator == .me ? .callRejectedTimeout : .callMissed
            
        case .rejectedUnknown:
            initiator == .me ? .callRejectedUnknown : .callMissed
        }
    }
}
