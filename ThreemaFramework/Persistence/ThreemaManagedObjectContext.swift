import CocoaLumberjackSwift
import CoreData
import Foundation

/// This class helps ensuring database integrity when objects are deleted.
/// If an integrity violation is detected, the app ends with a fatal error.
/// In some less severe cases, a warning is logged.
public final class ThreemaManagedObjectContext: NSManagedObjectContext {
    /// Crypto for encrypted fields of objects in this context
    let entityCryptoManager: EntityCryptoManager

    /// Set while `rollback()` is executing so `delete(_:)` skips its integrity validation:
    /// discarding freshly-inserted objects during a rollback is not an integrity violation.
    ///
    /// Only ever read/written on this context's own queue — all mutating access goes through
    /// `EntityManager`'s `perform*`/`save()`/`rollback()`/`fullRollback()`, which are confined to the
    /// context queue — so a plain `Bool` is sufficient and no cross-thread synchronization is needed.
    private var isRollback = false

    // MARK: - Lifecycle

    /// Create a new context
    /// - Parameters:
    ///   - concurrencyType: Concurrency type of the context
    ///   - entityCryptoManager: Crypto for encrypted fields of objects in this context
    init(
        concurrencyType: NSManagedObjectContextConcurrencyType,
        entityCryptoManager: EntityCryptoManager = .shared
    ) {
        self.entityCryptoManager = entityCryptoManager
        super.init(concurrencyType: concurrencyType)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("\(#function) not implemented")
    }

    // MARK: - Overrides

    override public func delete(_ object: NSManagedObject) {
        guard !isRollback else {
            super.delete(object)
            return
        }

        if let conversation = object as? ConversationEntity {
            delete(conversation)
        }
        else if let contact = object as? ContactEntity {
            delete(contact)
        }
        else if let message = object as? BaseMessageEntity {
            delete(message)
        }
        else {
            super.delete(object)
        }
    }

    override public func rollback() {
        isRollback = true
        defer { isRollback = false }
        super.rollback()
    }

    // MARK: - Private Helper Function

    private func delete(_ conversation: ConversationEntity) {
        guard verifyNoLeftOverMessages(in: Set([conversation])) else {
            fatalError()
        }

        super.delete(conversation)
    }

    private func delete(_ contact: ContactEntity) {
        if let conversations = contact.conversations {
            guard verifyNoLeftOverMessages(in: conversations) else {
                fatalError()
            }
        }

        if let conversations = contact.groupConversations {
            guard verifyNoLeftOverMessages(in: conversations, from: contact) else {
                fatalError()
            }
        }

        // We allow `contact.conversations` and `contact.groupConversations` to be not empty as this will be properly
        // handled by CoreData (nullify on delete of contact)

        super.delete(contact)
    }

    private func delete(_ message: BaseMessageEntity) {
        let fetchConversations = NSFetchRequest<NSFetchRequestResult>(entityName: "Conversation")
        fetchConversations.predicate = NSPredicate(format: "lastMessage = %@", message)

        guard let prevConversations = try? count(for: fetchConversations), prevConversations == 0 else {
            DDLogWarn("Delete message failed, it has still a reference to Conversation.lastMessage")
            return
        }

        return super.delete(message)
    }

    /// Verifies that no messages exist with a relation to the conversation
    ///  Will crash if the fetch request for messages fails
    /// - Parameter conversation: the conversation to verify
    /// - Returns: true if no messages were found, false if messages were found
    private func verifyNoLeftOverMessages(
        in conversations: Set<ConversationEntity>,
        from contact: ContactEntity? = nil
    ) -> Bool {
        let fetchMessages = NSFetchRequest<NSFetchRequestResult>(entityName: "Message")
        if let contact {
            fetchMessages.predicate = NSPredicate(format: "conversation IN %@ && sender = %@", conversations, contact)
        }
        else {
            fetchMessages.predicate = NSPredicate(format: "conversation IN %@", conversations)
        }

        guard let prevMessages = try? count(for: fetchMessages) else {
            fatalError()
        }

        return prevMessages == 0
    }
}
