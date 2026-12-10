import Foundation
import Testing
@testable import ThreemaFramework

struct CallSystemMessageWriterTests {

    private let identity = "TESTER01"
    private let date = Date(timeIntervalSince1970: 1_000_000)

    init() {
        AppGroup.setGroupID("group.ch.threema")
    }

    // MARK: - Mapping

    @Test(arguments: [
        (CallRecord.Outcome.ended, CallRecord.Initiator.me, SystemMessageEntity.SystemMessageEntityType.callEnded),
        (.ended, .peer, .callEnded),
        (.ended, .unknown, .callEnded),
        (.missed, .peer, .callMissed),
        (.missed, .unknown, .callMissed),
        (.rejected, .me, .callRejected),
        (.rejected, .peer, .callRejected),
        (.rejectedTimeout, .me, .callRejectedTimeout),
        (.rejectedTimeout, .peer, .callMissed),
        (.rejectedTimeout, .unknown, .callMissed),
        (.rejectedUnknown, .me, .callRejectedUnknown),
        (.rejectedUnknown, .peer, .callMissed),
        (.rejectedUnknown, .unknown, .callMissed),
    ])
    func systemMessageType(
        outcome: CallRecord.Outcome,
        initiator: CallRecord.Initiator,
        expected: SystemMessageEntity.SystemMessageEntityType
    ) {
        #expect(CallSystemMessageWriter.systemMessageType(for: outcome, initiator: initiator) == expected)
    }

    // MARK: - Written message

    @Test func endedCallWithDuration() throws {
        let (testDatabase, writer) = makeSUT()
        let previousLastUpdate = try prepareConversation(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .ended, duration: 90, date: date),
            initiator: .peer
        )

        let (systemMessage, conversation) = try fetch(written, in: testDatabase)
        #expect(systemMessage.type.intValue == SystemMessageEntity.SystemMessageEntityType.callEnded.rawValue)
        #expect(systemMessage.callDuration() == "01:30")
        #expect(systemMessage.isOwnMessage == false)
        #expect(try callInfo(of: systemMessage)["CallInitiator"] as? Bool == false)
        #expect(try callInfo(of: systemMessage)["DateString"] as? String == DateFormatter.shortStyleTimeNoDate(date))
        #expect(systemMessage.read.boolValue)
        #expect(systemMessage.readDate != nil)
        #expect(written.isUnread == false)
        #expect(conversation.lastMessage?.objectID == written.systemMessageObjectID)
        #expect(conversation.lastUpdate == previousLastUpdate)
    }

    @Test func endedCallPlacedByUsWithoutDuration() throws {
        let (testDatabase, writer) = makeSUT()
        try prepareConversation(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .ended, duration: nil, date: date),
            initiator: .me
        )

        let (systemMessage, _) = try fetch(written, in: testDatabase)
        #expect(systemMessage.type.intValue == SystemMessageEntity.SystemMessageEntityType.callEnded.rawValue)
        #expect(systemMessage.callDuration() == nil)
        #expect(systemMessage.isOwnMessage)
        #expect(try callInfo(of: systemMessage)["CallInitiator"] as? Bool == true)
        #expect(systemMessage.read.boolValue)
    }

    @Test func missedCallIsUnreadAndBumpsLastUpdate() throws {
        let (testDatabase, writer) = makeSUT()
        let previousLastUpdate = try prepareConversation(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .missed, duration: nil, date: date),
            initiator: .peer
        )

        let (systemMessage, conversation) = try fetch(written, in: testDatabase)
        #expect(systemMessage.type.intValue == SystemMessageEntity.SystemMessageEntityType.callMissed.rawValue)
        #expect(systemMessage.isOwnMessage == false)
        #expect(systemMessage.read.boolValue == false)
        #expect(written.isUnread)
        let lastUpdate = try #require(conversation.lastUpdate)
        #expect(lastUpdate > previousLastUpdate)
    }

    @Test func rejectedTimeoutOfOurCallIsUnread() throws {
        let (testDatabase, writer) = makeSUT()
        try prepareConversation(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .rejectedTimeout, duration: nil, date: date),
            initiator: .me
        )

        let (systemMessage, _) = try fetch(written, in: testDatabase)
        #expect(
            systemMessage.type.intValue == SystemMessageEntity.SystemMessageEntityType.callRejectedTimeout.rawValue
        )
        #expect(systemMessage.isOwnMessage)
        #expect(written.isUnread)
    }

    @Test func rejectedCallIsRead() throws {
        let (testDatabase, writer) = makeSUT()
        try prepareConversation(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .rejected, duration: nil, date: date),
            initiator: .peer
        )

        let (systemMessage, _) = try fetch(written, in: testDatabase)
        #expect(systemMessage.type.intValue == SystemMessageEntity.SystemMessageEntityType.callRejected.rawValue)
        #expect(systemMessage.read.boolValue)
        #expect(written.isUnread == false)
    }

    @Test func forwardSecurityModeFromContact() throws {
        let (testDatabase, writer) = makeSUT()
        try prepareConversation(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .ended, duration: 10, date: date),
            initiator: .peer
        )

        let expected = try testDatabase.entityManager.performAndWait {
            let contact = try #require(testDatabase.entityManager.entityFetcher.contactEntity(for: identity))
            return Contact(contactEntity: contact).forwardSecurityMode.rawValue
        }
        let (systemMessage, _) = try fetch(written, in: testDatabase)
        #expect(systemMessage.forwardSecurityMode.intValue == Int(expected))
    }

    @Test func conversationIsCreatedIfMissing() throws {
        let (testDatabase, writer) = makeSUT()
        createContact(in: testDatabase)

        let written = try write(
            with: writer,
            in: testDatabase,
            closure: .init(outcome: .missed, duration: nil, date: date),
            initiator: .peer
        )

        let conversation = testDatabase.entityManager.performAndWait {
            testDatabase.entityManager.entityFetcher.conversationEntity(for: identity)
        }
        #expect(conversation?.objectID == written.conversationObjectID)
    }

    @Test func objectIDsArePermanentBeforeTheSave() throws {
        let (testDatabase, writer) = makeSUT()
        try prepareConversation(in: testDatabase)

        let written = try #require(
            writer.writeSystemMessage(
                for: .init(outcome: .missed, duration: nil, date: date),
                initiator: .peer,
                contactIdentity: identity
            )
        )

        #expect(written.systemMessageObjectID.isTemporaryID == false)
        #expect(written.conversationObjectID.isTemporaryID == false)

        testDatabase.entityManager.performAndWaitSave { }
        let (systemMessage, _) = try fetch(written, in: testDatabase)
        #expect(systemMessage.objectID == written.systemMessageObjectID)
    }

    @Test func missingContactWritesNothing() {
        let (testDatabase, writer) = makeSUT()
        let entityManager = testDatabase.entityManager

        let written = entityManager.performAndWaitSave {
            writer.writeSystemMessage(
                for: .init(outcome: .missed, duration: nil, date: date),
                initiator: .peer,
                contactIdentity: identity
            )
        }

        #expect(written == nil)
    }

    @Test func nothingIsWrittenForScreenshots() throws {
        let testDatabase = TestDatabase()
        let writer = CallSystemMessageWriter(entityManager: testDatabase.entityManager, isRunningForScreenshots: true)
        try prepareConversation(in: testDatabase)
        let entityManager = testDatabase.entityManager

        let written = entityManager.performAndWaitSave {
            writer.writeSystemMessage(
                for: .init(outcome: .missed, duration: nil, date: date),
                initiator: .peer,
                contactIdentity: identity
            )
        }

        #expect(written == nil)
        let lastMessage = entityManager.performAndWait {
            entityManager.entityFetcher.conversationEntity(for: identity)?.lastMessage
        }
        #expect(lastMessage == nil)
    }

    // MARK: - Helpers

    private func makeSUT() -> (TestDatabase, CallSystemMessageWriter) {
        let testDatabase = TestDatabase()
        let writer = CallSystemMessageWriter(entityManager: testDatabase.entityManager, isRunningForScreenshots: false)
        return (testDatabase, writer)
    }

    @discardableResult
    private func createContact(in testDatabase: TestDatabase) -> ContactEntity {
        testDatabase.preparer.save {
            testDatabase.preparer.createContact(identity: identity)
        }
    }

    /// Create contact and conversation, with a `lastUpdate` in the past
    /// - Returns: The conversation's `lastUpdate`
    @discardableResult
    private func prepareConversation(in testDatabase: TestDatabase) throws -> Date {
        createContact(in: testDatabase)
        let entityManager = testDatabase.entityManager
        let lastUpdate = Date(timeIntervalSince1970: 0)
        try entityManager.performAndWaitSave {
            let conversation = try #require(entityManager.conversation(for: identity, createIfNotExisting: true))
            conversation.lastUpdate = lastUpdate
        }
        return lastUpdate
    }

    private func write(
        with writer: CallSystemMessageWriter,
        in testDatabase: TestDatabase,
        closure: CallRecord.Closure,
        initiator: CallRecord.Initiator
    ) throws -> CallSystemMessageWriter.WrittenMessage {
        let written = testDatabase.entityManager.performAndWaitSave {
            writer.writeSystemMessage(for: closure, initiator: initiator, contactIdentity: identity)
        }
        return try #require(written)
    }

    private func fetch(
        _ written: CallSystemMessageWriter.WrittenMessage,
        in testDatabase: TestDatabase
    ) throws -> (SystemMessageEntity, ConversationEntity) {
        let entityManager = testDatabase.entityManager
        return try entityManager.performAndWait {
            let systemMessage = try #require(
                entityManager.entityFetcher.existingObject(with: written.systemMessageObjectID) as? SystemMessageEntity
            )
            let conversation = try #require(
                entityManager.entityFetcher.existingObject(with: written.conversationObjectID) as? ConversationEntity
            )
            return (systemMessage, conversation)
        }
    }

    private func callInfo(of systemMessage: SystemMessageEntity) throws -> [String: Any] {
        let arg = try #require(systemMessage.arg)
        return try #require(try JSONSerialization.jsonObject(with: arg) as? [String: Any])
    }
}
