import CocoaLumberjackSwift
import Foundation
import Intents
import ThreemaProtocols

// Consist of sender identity (`String`) and the ID of the message
typealias PendingUserNotificationKey = String

public final class PendingUserNotification: NSObject, NSSecureCoding {
    public static var supportsSecureCoding = true
    
    let key: PendingUserNotificationKey
    var contentKey: PendingUserNotificationKey
    var threemaPushNotification: ThreemaPushNotification?
    public internal(set) var abstractMessage: AbstractMessage?
    public internal(set) var baseMessage: BaseMessageEntity? {
        didSet {
            baseMessageID = baseMessage?.id
        }
    }
    
    var baseMessageID: Data?
    public internal(set) var stage: UserNotificationStage = .initial
    var fireDate: Date?
    
    enum Keys {
        static let key = "key"
        static let contentKey = "contentKey"
        static let threemaPushNotification = "threemaPushNotification"
        static let abstractMessage = "abstractMessage"
        static let baseMessageID = "baseMessageId"
        static let stage = "stage"
        static let fireDate = "fireDate"
    }
    
    public init(key: String) {
        self.key = key
        self.contentKey = key
    }
    
    public required init?(coder: NSCoder) {
        guard let dKey = coder.decodeObject(forKey: "key") as? String else {
            return nil
        }
        self.key = dKey
        self.contentKey = coder.decodeObject(forKey: "contentKey") as? String ?? dKey
        self.threemaPushNotification = coder.decodeObject(
            of: [ThreemaPushNotification.self],
            forKey: Keys.threemaPushNotification
        ) as? ThreemaPushNotification
        self.abstractMessage = try? coder.decodeTopLevelObject(
            of: [AbstractMessage.self],
            forKey: Keys.abstractMessage
        ) as? AbstractMessage
        self.baseMessageID = coder.decodeObject(forKey: Keys.baseMessageID) as? Data
        if let stageRawValue = coder.decodeObject(forKey: Keys.stage) as? String {
            self.stage = UserNotificationStage(rawValue: stageRawValue) ?? .initial
        }
        self.fireDate = coder.decodeObject(forKey: Keys.fireDate) as? Date
    }
    
    public func encode(with coder: NSCoder) {
        coder.encode(key, forKey: Keys.key)
        coder.encode(contentKey, forKey: Keys.contentKey)
        coder.encode(threemaPushNotification, forKey: Keys.threemaPushNotification)
        coder.encode(abstractMessage, forKey: Keys.abstractMessage)
        coder.encode(baseMessageID, forKey: Keys.baseMessageID)
        coder.encode(stage.rawValue, forKey: Keys.stage)
        coder.encode(fireDate, forKey: Keys.fireDate)
    }
    
    public var isGroupMessage: Bool? {
        // `flagGroupMessage` is deprecated. If it is missing we don't know whether it is a group message or not
        // We thus do not use it for determining whether this is a group message or not
        if let baseMessage,
           let managedObjectContext = baseMessage.managedObjectContext {
            managedObjectContext.performAndWait {
                baseMessage.isGroupMessage
            }
        }
        else if let msg = abstractMessage {
            msg.flagGroupMessage()
        }
        else if let push = threemaPushNotification {
            push.command == .newGroupMessage
        }
        else {
            nil
        }
    }
    
    public var messageID: String? {
        if let baseMessage,
           let managedObjectContext = baseMessage.managedObjectContext {
            managedObjectContext.performAndWait {
                baseMessage.id.hexString
            }
        }
        else if let id = abstractMessage?.messageID {
            id.hexString
        }
        else if let id = threemaPushNotification?.messageID {
            id
        }
        else {
            nil
        }
    }
    
    /// Does this notification come from taking a reaction back, rather than applying one?
    var isReactionWithdrawal: Bool {
        let decoded = (abstractMessage as? ReactionMessage)?.decoded
            ?? (abstractMessage as? GroupReactionMessage)?.decoded

        guard let action = decoded?.action, case .withdraw = action else {
            return false
        }
        return true
    }

    public var senderIdentity: String? {
        if let threemaPushNotification {
            return threemaPushNotification.from
        }
        if let abstractMessage,
           let from = abstractMessage.fromIdentity {
            return from
        }
        if let baseMessage,
           let managedObjectContext = baseMessage.managedObjectContext {
            return managedObjectContext.performAndWait {
                baseMessage.sender?.identity
            }
        }
        
        return nil
    }
}

extension PendingUserNotification {
    
    var interaction: INInteraction? {
        guard let senderIdentity,
              stage == .final else {
            return nil
        }

        let businessInjector = BusinessInjector(forBackgroundProcess: true)
        let intentCreator = IntentCreator(
            myIdentity: businessInjector.profileStore.profile.myIdentity,
            userSettings: businessInjector.userSettings,
            entityManager: businessInjector.entityManager
        )

        // Differentiate between groups and 1-1 conversation
        if let abstractMessage = abstractMessage as? AbstractGroupMessage {
            return intentCreator.inSendMessageIntentInteraction(
                for: abstractMessage.groupID,
                creatorID: abstractMessage.groupCreator,
                contactID: senderIdentity,
                direction: .incoming
            )
        }
        else {
            return intentCreator.inSendMessageIntentInteraction(for: senderIdentity, direction: .incoming)
        }
    }
}

extension PendingUserNotificationKey {
    static func key(for threemaPush: ThreemaPushNotification) -> PendingUserNotificationKey? {
        threemaPush.from + threemaPush.messageID
    }

    static func key(for abstractMessage: AbstractMessage) -> PendingUserNotificationKey? {
        key(identity: abstractMessage.fromIdentity, messageID: abstractMessage.messageID)
    }

    static func key(for boxedMessage: BoxedMessage) -> PendingUserNotificationKey? {
        key(identity: boxedMessage.fromIdentity, messageID: boxedMessage.messageID)
    }

    /// Content key of the notification showing the reactions to a message.
    /// - Parameter reactedMessageID: ID of the message that was reacted to
    /// - Returns: Content key for the reaction notification of that message
    static func reactionKey(reactedMessageID: Data) -> PendingUserNotificationKey {
        "REACTION-\(reactedMessageID.hexString)"
    }

    static func key(identity: String?, messageID: Data?) -> PendingUserNotificationKey? {
        guard let identity, let messageID else {
            return nil
        }

        return identity + messageID.hexString
    }
}
