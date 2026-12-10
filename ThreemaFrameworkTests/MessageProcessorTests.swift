import Foundation
import Testing
import ThreemaEssentials
import ThreemaProtocols

@testable import ThreemaFramework

// The test database uses a `mainQueueConcurrencyType` Core Data context (see `DatabaseContextMock`), so the suite must
// run on the main thread. See `PersistenceMigrationTests` for the full reasoning.
@MainActor
@Suite("Message processor edit and delete messages", .timeLimit(.minutes(1)))
struct MessageProcessorTests {

    enum ChangeKind: CaseIterable {
        case edit
        case delete
    }

    enum ConversationKind: CaseIterable {
        case oneToOne
        case group
    }

    private enum ProcessingResult {
        case completed(AbstractMessage?)
        case failed(Error?)
    }

    /// Conversation with the contact or group member sending the incoming edit and delete messages
    private struct TestConversation {
        let entity: ConversationEntity
        let sender: ContactEntity
        let senderIdentity: String
        let groupID: Data?
    }

    /// State of the referred message after processing
    private struct ReferredMessageState {
        let text: String?
        let isDeleted: Bool
    }

    private static let originalText = "Original"
    private static let editedText = "Edited"
    private static let groupCreatorIdentity = "CREATOR1"

    // Fixed IDs keep every run identical, each test has its own database
    private static let referredMessageID = Data([0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
    private static let unknownMessageID = Data([0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
    private static let groupID = Data(repeating: 0x03, count: ThreemaProtocol.groupIDLength)
    private static let senderPublicKey = Data(repeating: 0x04, count: 32)

    private let testDatabase: TestDatabase
    private let myIdentityStoreMock: MyIdentityStoreMock
    private let groupManagerMock: GroupManagerMock

    init() {
        AppGroup.setGroupID("group.ch.threema")

        self.testDatabase = TestDatabase()
        self.myIdentityStoreMock = MyIdentityStoreMock()
        // A mock instead of `GroupManager`, which creates groups with a `PushSettingManager` on the app database
        self.groupManagerMock = GroupManagerMock(myIdentityStoreMock)
    }

    // MARK: - Tests

    @Test(
        "A change of the original sender is applied",
        arguments: ChangeKind.allCases,
        ConversationKind.allCases
    )
    func changeOfOriginalSender(change: ChangeKind, conversationKind: ConversationKind) async throws {
        let conversation = try createConversation(conversationKind)
        createReferredMessage(in: conversation, isOwn: false)

        let result = try await process(makeMessage(change, referring: Self.referredMessageID, in: conversation))

        let message = try #require(completedMessage(of: result))
        #expect(message.fromIdentity == conversation.senderIdentity)

        let state = try #require(referredMessageState(in: conversation))
        switch change {
        case .edit:
            #expect(state.text == Self.editedText)
        case .delete:
            #expect(state.isDeleted)
        }
    }

    @Test(
        "A change of an unknown message completes without changes, so the leader reflects it",
        arguments: ChangeKind.allCases,
        ConversationKind.allCases
    )
    func changeOfUnknownMessage(change: ChangeKind, conversationKind: ConversationKind) async throws {
        let conversation = try createConversation(conversationKind)
        createReferredMessage(in: conversation, isOwn: false)
        let incomingMessage = try makeMessage(change, referring: Self.unknownMessageID, in: conversation)

        let result = await process(incomingMessage)

        let message = try #require(completedMessage(of: result))
        #expect(message === incomingMessage)

        let state = try #require(referredMessageState(in: conversation))
        #expect(state.text == Self.originalText)
        #expect(!state.isDeleted)
    }

    @Test(
        "A change from a sender who is not the original sender is discarded",
        arguments: ChangeKind.allCases,
        ConversationKind.allCases
    )
    func changeOfOtherSender(change: ChangeKind, conversationKind: ConversationKind) async throws {
        let conversation = try createConversation(conversationKind)
        createReferredMessage(in: conversation, isOwn: true)

        let result = try await process(makeMessage(change, referring: Self.referredMessageID, in: conversation))

        guard case let .failed(error) = result else {
            Issue.record("Expected processing to fail, got \(result)")
            return
        }
        #expect((error as NSError?)?.code == ThreemaProtocolError.messageSenderMismatch.rawValue)

        let state = try #require(referredMessageState(in: conversation))
        #expect(state.text == Self.originalText)
        #expect(!state.isDeleted)
    }

    @Test(
        "A change from a sender who is not the original sender of an unknown message completes without changes",
        arguments: ChangeKind.allCases,
        ConversationKind.allCases
    )
    func changeOfOtherSenderOfUnknownMessage(change: ChangeKind, conversationKind: ConversationKind) async throws {
        let conversation = try createConversation(conversationKind)
        createReferredMessage(in: conversation, isOwn: true)
        let incomingMessage = try makeMessage(change, referring: Self.unknownMessageID, in: conversation)

        let result = await process(incomingMessage)

        let message = try #require(completedMessage(of: result))
        #expect(message === incomingMessage)

        let state = try #require(referredMessageState(in: conversation))
        #expect(state.text == Self.originalText)
        #expect(!state.isDeleted)
    }

    // MARK: - Processing

    private func makeMessageProcessor() -> MessageProcessor {
        let userSettingsMock = UserSettingsMock()
        let contactStoreMock = ContactStoreMock(callOnCompletion: true)
        let taskManagerMock = TaskManagerMock()

        let fsmp = ForwardSecurityMessageProcessor(
            dhSessionStore: InMemoryDHSessionStore(),
            identityStore: myIdentityStoreMock,
            messageSender: MessageSenderMock(),
            taskManager: taskManagerMock
        )

        return MessageProcessor(
            MessageProcessorDelegateMock(),
            groupManager: groupManagerMock,
            entityManager: testDatabase.entityManager,
            fsmp: fsmp,
            nonceGuard: NonceGuardMock(),
            myIdentityStore: myIdentityStoreMock,
            userSettings: userSettingsMock,
            contactStore: contactStoreMock,
            serverConnector: ServerConnectorMock()
        )
    }

    private func process(_ message: AbstractMessage) async -> ProcessingResult {
        let messageProcessor = makeMessageProcessor()

        return await withCheckedContinuation { continuation in
            messageProcessor.processIncomingAbstractMessage(
                message,
                senderPublicKey: Self.senderPublicKey,
                onCompletion: { processedMessage, _ in
                    continuation.resume(returning: .completed(processedMessage))
                },
                onError: { error, _ in
                    continuation.resume(returning: .failed(error))
                }
            )
        }
    }

    /// Message returned on completion, `nil` if processing failed or completed without message (which is not reflected)
    private func completedMessage(of result: ProcessingResult) -> AbstractMessage? {
        guard case let .completed(message) = result else {
            Issue.record("Expected processing to complete, got \(result)")
            return nil
        }
        return message
    }

    // MARK: - Test data

    private func createConversation(_ kind: ConversationKind) throws -> TestConversation {
        let databasePreparer = testDatabase.preparer

        switch kind {
        case .oneToOne:
            let senderIdentity = "ECHOECHO"
            let (sender, conversation) = databasePreparer.save {
                let sender = databasePreparer.createContact(identity: senderIdentity)
                return (sender, databasePreparer.createConversation(contactEntity: sender))
            }
            return TestConversation(
                entity: conversation,
                sender: sender,
                senderIdentity: senderIdentity,
                groupID: nil
            )

        case .group:
            let senderIdentity = "MEMBER01"
            let (_, groupEntity, conversation) = databasePreparer.createGroup(
                groupID: Self.groupID,
                groupCreatorIdentity: Self.groupCreatorIdentity,
                members: [senderIdentity, "MEMBER02"],
                myIdentityStoreMock: myIdentityStoreMock
            )
            let group = databasePreparer.save {
                Group(
                    myIdentityStore: myIdentityStoreMock,
                    userSettings: UserSettingsMock(),
                    pushSettingManager: PushSettingManagerMock(),
                    groupEntity: groupEntity,
                    conversation: conversation,
                    lastSyncRequest: nil
                )
            }
            groupManagerMock.getGroupReturns.append(group)
            let sender = try #require(databasePreparer.save {
                conversation.members?.first { $0.identity == senderIdentity }
            })
            return TestConversation(
                entity: conversation,
                sender: sender,
                senderIdentity: senderIdentity,
                groupID: Self.groupID
            )
        }
    }

    /// Create the referred text message, either sent by the user or by the sender of the conversation
    private func createReferredMessage(in conversation: TestConversation, isOwn: Bool) {
        let databasePreparer = testDatabase.preparer
        databasePreparer.save {
            databasePreparer.createTextMessage(
                conversation: conversation.entity,
                text: Self.originalText,
                id: Self.referredMessageID,
                isOwn: isOwn,
                sender: isOwn ? nil : conversation.sender,
                remoteSentDate: Date(timeIntervalSince1970: 1_000_000)
            )
        }
    }

    private func referredMessageState(in conversation: TestConversation) -> ReferredMessageState? {
        let entityManager = testDatabase.entityManager
        return entityManager.performAndWait {
            guard let message = entityManager.entityFetcher.message(
                with: Self.referredMessageID,
                in: conversation.entity
            ) else {
                return nil
            }
            return ReferredMessageState(
                text: (message as? TextMessageEntity)?.text,
                isDeleted: message.deletedAt != nil
            )
        }
    }

    private func makeMessage(
        _ change: ChangeKind,
        referring messageID: Data,
        in conversation: TestConversation
    ) throws -> AbstractMessage {
        let message: AbstractMessage

        switch (change, conversation.groupID) {
        case (.edit, nil):
            let editMessage = EditMessage()
            try editMessage.fromRawProtoBufMessage(rawProtobufMessage: makeE2eEditMessage(referring: messageID))
            message = editMessage

        case (.delete, nil):
            let deleteMessage = DeleteMessage()
            try deleteMessage.fromRawProtoBufMessage(rawProtobufMessage: makeE2eDeleteMessage(referring: messageID))
            message = deleteMessage

        case let (.edit, groupID?):
            let editMessage = EditGroupMessage()
            editMessage.groupID = groupID
            editMessage.groupCreator = Self.groupCreatorIdentity
            try editMessage.fromRawProtoBufMessage(rawProtobufMessage: makeE2eEditMessage(referring: messageID))
            message = editMessage

        case let (.delete, groupID?):
            let deleteMessage = DeleteGroupMessage()
            deleteMessage.groupID = groupID
            deleteMessage.groupCreator = Self.groupCreatorIdentity
            try deleteMessage.fromRawProtoBufMessage(rawProtobufMessage: makeE2eDeleteMessage(referring: messageID))
            message = deleteMessage
        }

        message.fromIdentity = conversation.senderIdentity
        message.toIdentity = myIdentityStoreMock.identity
        message.nonce = BytesUtility.generateMessageNonce()
        return message
    }

    private func makeE2eEditMessage(referring messageID: Data) throws -> NSData {
        let e2eEditMessage = try CspE2e_EditMessage.with { message in
            message.messageID = try messageID.littleEndian()
            message.text = Self.editedText
        }
        return try e2eEditMessage.serializedData() as NSData
    }

    private func makeE2eDeleteMessage(referring messageID: Data) throws -> NSData {
        let e2eDeleteMessage = try CspE2e_DeleteMessage.with { message in
            message.messageID = try messageID.littleEndian()
        }
        return try e2eDeleteMessage.serializedData() as NSData
    }
}
