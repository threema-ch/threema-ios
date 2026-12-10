import Foundation
import Testing
import ThreemaProtocols

@testable import ThreemaFramework

// The test database uses a `mainQueueConcurrencyType` Core Data context (see `DatabaseContextMock`), so the suite must
// run on the main thread. See `PersistenceMigrationTests` for the full reasoning.
@MainActor
@Suite("Entity manager edit and delete of an unknown message", .timeLimit(.minutes(1)))
struct EntityManagerReferredMessageTests {

    enum ChangeKind: CaseIterable {
        case edit
        case delete
    }

    // Fixed IDs keep every run identical, each test has its own database
    private static let existingMessageID = Data([0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
    private static let unknownMessageID = Data([0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
    private static let senderIdentity = "ECHOECHO"

    private let testDatabase = TestDatabase()
    private let myIdentityStoreMock = MyIdentityStoreMock()

    init() {
        AppGroup.setGroupID("group.ch.threema")
    }

    @Test("A change of an unknown message throws the matching not found error", arguments: ChangeKind.allCases)
    func changeOfUnknownMessage(change: ChangeKind) throws {
        let databasePreparer = testDatabase.preparer
        let conversation = databasePreparer.save {
            let sender = databasePreparer.createContact(identity: Self.senderIdentity)
            let conversation = databasePreparer.createConversation(contactEntity: sender)
            databasePreparer.createTextMessage(
                conversation: conversation,
                text: "Original",
                id: Self.existingMessageID,
                isOwn: false,
                sender: sender,
                remoteSentDate: Date(timeIntervalSince1970: 1_000_000)
            )
            return conversation
        }

        let entityManager = testDatabase.entityManager
        let myIdentity = myIdentityStoreMock.identity

        switch change {
        case .edit:
            let editMessage = EditMessage()
            editMessage.fromIdentity = Self.senderIdentity
            let e2eEditMessage = try CspE2e_EditMessage.with { message in
                message.messageID = try Self.unknownMessageID.littleEndian()
                message.text = "Edited"
            }
            try editMessage.fromRawProtoBufMessage(rawProtobufMessage: e2eEditMessage.serializedData() as NSData)

            #expect(throws: ThreemaProtocolError.messageToEditNotFound) {
                try entityManager.editMessage(for: editMessage, conversation: conversation, myIdentity: myIdentity)
            }

        case .delete:
            let deleteMessage = DeleteMessage()
            deleteMessage.fromIdentity = Self.senderIdentity
            let e2eDeleteMessage = try CspE2e_DeleteMessage.with { message in
                message.messageID = try Self.unknownMessageID.littleEndian()
            }
            try deleteMessage.fromRawProtoBufMessage(rawProtobufMessage: e2eDeleteMessage.serializedData() as NSData)

            #expect(throws: ThreemaProtocolError.messageToDeleteNotFound) {
                try entityManager.deleteMessage(for: deleteMessage, conversation: conversation, myIdentity: myIdentity)
            }
        }

        let existingMessage = entityManager.performAndWait {
            entityManager.entityFetcher.message(with: Self.existingMessageID, in: conversation)
        }
        #expect(existingMessage != nil)
        #expect(entityManager.performAndWait { existingMessage?.deletedAt } == nil)
    }
}
