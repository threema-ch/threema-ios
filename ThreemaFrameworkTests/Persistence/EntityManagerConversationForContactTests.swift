import Testing
@testable import ThreemaFramework

@Suite
struct EntityManagerConversationForContactTests {

    private let testDatabase = TestDatabase()

    @Test func `Hidden contact without conversation stays hidden if no conversation is created`() throws {
        let contactEntity = testDatabase.preparer.save {
            let contactEntity = testDatabase.preparer.createContact(identity: "ABCDEFGH")
            contactEntity.isHidden = true
            return contactEntity
        }

        let conversation = testDatabase.entityManager.performAndWait {
            testDatabase.entityManager.conversation(forContact: contactEntity, createIfNotExisting: false)
        }

        #expect(conversation == nil)
        #expect(testDatabase.entityManager.performAndWait { contactEntity.isHidden })
    }

    @Test func `Hidden contact with conversation stays hidden on lookup`() throws {
        let contactEntity = testDatabase.preparer.save {
            let contactEntity = testDatabase.preparer.createContact(identity: "ABCDEFGH")
            contactEntity.isHidden = true
            testDatabase.preparer.createConversation(contactEntity: contactEntity)
            return contactEntity
        }

        let conversation = testDatabase.entityManager.performAndWait {
            testDatabase.entityManager.conversation(forContact: contactEntity, createIfNotExisting: false)
        }

        #expect(conversation != nil)
        #expect(testDatabase.entityManager.performAndWait { contactEntity.isHidden })
    }
}
