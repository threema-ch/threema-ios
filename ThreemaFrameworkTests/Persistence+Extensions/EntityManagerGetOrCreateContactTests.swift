import CoreData
import Foundation
import Testing

@testable import ThreemaFramework

// The test database uses a `mainQueueConcurrencyType` Core Data context (see `DatabaseContextMock`), so the suite must
// run on the main thread. See `PersistenceMigrationTests` for the full reasoning.
@MainActor
@Suite("Entity manager get or create contact", .timeLimit(.minutes(1)))
struct EntityManagerGetOrCreateContactTests {

    private static let identity = "ECHOECHO"
    private static let publicKey = Data(repeating: 0x01, count: 32)

    @Test("A contact inserted in the main context after the lookup in the current context is used, not duplicated")
    func contactInsertedInMainContextAfterCurrentContextLookup() async throws {
        AppGroup.setGroupID("group.ch.threema")
        let testDatabase = TestDatabase()
        let backgroundEntityManager = testDatabase.backgroundEntityManager
        let mainEntityManager = testDatabase.entityManager
        let preparer = testDatabase.preparer

        // Off the main thread like in the app: on the main thread, the main context lookup within
        // `getOrCreateContactQueue` and the background context deadlocks
        let (contactID, insertedContactID) = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(NSManagedObjectID, NSManagedObjectID?), Error>) in
            DispatchQueue.global().async {
                do {
                    var insertedContactID: NSManagedObjectID?

                    let contact = try backgroundEntityManager.getOrCreateContact(
                        identity: Self.identity,
                        publicKey: Self.publicKey,
                        sortOrderFirstName: true,
                        afterCurrentDBContextLookup: {
                            let insertedContact = preparer.save {
                                preparer.createContact(publicKey: Self.publicKey, identity: Self.identity)
                            }
                            // Read after saving, the object ID is permanent then
                            insertedContactID = mainEntityManager.performAndWait { insertedContact.objectID }
                        }
                    )

                    continuation.resume(returning: (contact.objectID, insertedContactID))
                }
                catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        let mainContactID = try #require(insertedContactID)
        #expect(!mainContactID.isTemporaryID)
        #expect(contactID == mainContactID)

        let contactCount = mainEntityManager.performAndWait {
            mainEntityManager.entityFetcher.contactEntities(for: Self.identity)?.count
        }
        #expect(contactCount == 1)
    }
}
