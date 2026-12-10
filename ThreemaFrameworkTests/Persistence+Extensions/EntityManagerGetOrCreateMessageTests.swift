import CoreData
import Foundation
import Testing

@testable import ThreemaFramework

// The test database uses a `mainQueueConcurrencyType` Core Data context (see `DatabaseContextMock`), so the suite must
// run on the main thread. See `PersistenceMigrationTests` for the full reasoning.
@MainActor
@Suite("Entity manager get or create message", .timeLimit(.minutes(1)))
struct EntityManagerGetOrCreateMessageTests {

    private enum TestError: Error {
        case conversationNotFound
    }

    private static let identity = "ECHOECHO"
    private static let messageID = Data([0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])

    @Test("A message inserted in the main context after the lookup in the current context is used, not created again")
    func messageInsertedInMainContextAfterCurrentContextLookup() async throws {
        AppGroup.setGroupID("group.ch.threema")
        let testDatabase = TestDatabase()
        let preparer = testDatabase.preparer
        preparer.save {
            preparer.createConversation(contactEntity: preparer.createContact(identity: Self.identity))
        }

        let abstractMessage = BoxTextMessage()
        abstractMessage.messageID = Self.messageID
        abstractMessage.fromIdentity = Self.identity
        abstractMessage.toIdentity = Self.identity
        abstractMessage.text = "Text"

        let backgroundEntityManager = testDatabase.backgroundEntityManager
        let mainEntityManager = testDatabase.entityManager
        let myIdentity = MyIdentityStoreMock().identity

        // Off the main thread like in the app: on the main thread, the main context lookup within
        // `getOrCreateMessageQueue` and the background context deadlocks
        let (messageID, insertedMessageID) = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(NSManagedObjectID, NSManagedObjectID?), Error>) in
            DispatchQueue.global().async {
                do {
                    let (conversation, sender) = backgroundEntityManager.performAndWait {
                        (
                            backgroundEntityManager.entityFetcher.conversationEntity(for: Self.identity),
                            backgroundEntityManager.entityFetcher.contactEntity(for: Self.identity)
                        )
                    }
                    guard let conversation else {
                        throw TestError.conversationNotFound
                    }

                    var insertedMessageID: NSManagedObjectID?

                    let message = try backgroundEntityManager.getOrCreateMessage(
                        for: abstractMessage,
                        sender: sender,
                        conversation: conversation,
                        thumbnail: nil,
                        myIdentity: myIdentity,
                        afterCurrentDBContextLookup: {
                            let insertedMessage = preparer.save { () -> TextMessageEntity? in
                                guard let mainConversation = mainEntityManager.entityFetcher
                                    .conversationEntity(for: Self.identity) else {
                                    return nil
                                }
                                return preparer.createTextMessage(
                                    conversation: mainConversation,
                                    delivered: false,
                                    id: Self.messageID,
                                    isOwn: false,
                                    sender: mainEntityManager.entityFetcher.contactEntity(for: Self.identity),
                                    remoteSentDate: nil
                                )
                            }
                            // Read after saving, the object ID is permanent then
                            insertedMessageID = mainEntityManager.performAndWait { insertedMessage?.objectID }
                        }
                    )

                    continuation.resume(returning: (message.objectID, insertedMessageID))
                }
                catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        let mainMessageID = try #require(insertedMessageID)
        #expect(!mainMessageID.isTemporaryID)
        #expect(messageID == mainMessageID)
    }
}
