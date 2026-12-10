import CoreData
import Foundation
import Testing
@testable import ThreemaFramework

struct CallTrackerTests {

    private let peer = "TESTER01"
    private let otherPeer = "TESTER02"
    /// Recent, because `EntityFetcher.callEntities(with:and:)` only returns calls of the past two weeks
    private let t0 = Date.now.addingTimeInterval(-3600)

    init() {
        AppGroup.setGroupID("group.ch.threema")
    }

    // MARK: - Recording

    @Test func messagesOfOneCallShareOneRow() {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.clock.now = t0.addingTimeInterval(2)
        sut.tracker.record(ringing(callID: 1), origin: .sentHere)

        let entities = callEntities(in: sut.testDatabase)
        #expect(entities.count == 1)
        #expect(entities.first?.record == CallRecord(
            firstSeenAt: t0,
            initiator: .peer,
            ringingAt: t0.addingTimeInterval(2)
        ))
    }

    @Test func sameCallIDWithDifferentContactsGivesTwoRows() {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.tracker.record(offer(callID: 1, contactIdentity: otherPeer), origin: .received)

        #expect(callEntities(in: sut.testDatabase).count == 2)
    }

    @Test func iceCandidatesAreIgnored() {
        let sut = makeSUT()

        let ice = VoIPCallIceCandidatesMessage(
            removed: false,
            candidates: [],
            callID: VoIPCallID(callID: 1),
            isOutgoing: false,
            completion: nil
        )
        ice.contactIdentity = peer
        sut.tracker.record(ice, origin: .received)

        #expect(callEntities(in: sut.testDatabase).isEmpty)
    }

    @Test func unknownContactIsDropped() {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1, contactIdentity: "UNKNOWN1"), origin: .received)
        sut.tracker.record(hangup(callID: 1, contactIdentity: "UNKNOWN1"), origin: .received)

        #expect(callEntities(in: sut.testDatabase).isEmpty)
        #expect(sut.writer.calls.isEmpty)
    }

    @Test func missingContactIdentityIsDropped() {
        let sut = makeSUT()
        let message = offer(callID: 1)
        message.contactIdentity = nil

        sut.tracker.record(message, origin: .received)

        #expect(callEntities(in: sut.testDatabase).isEmpty)
    }

    @Test func fallbackContactIdentityIsUsedWithoutOne() {
        let sut = makeSUT()
        let message = offer(callID: 1)
        message.contactIdentity = nil

        sut.tracker.record(message, origin: .received, fallbackContactIdentity: peer)

        #expect(callEntities(in: sut.testDatabase).map(\.identity) == [peer])
    }

    @Test func contactIdentityOfMessageWinsOverFallback() {
        let sut = makeSUT()

        // As in the NSE, where the fallback of a reflected outgoing hangup is our own identity
        sut.tracker.record(hangup(callID: 1), origin: .reflectedOutgoing, fallbackContactIdentity: otherPeer)

        #expect(callEntities(in: sut.testDatabase).map(\.identity) == [peer])
    }

    @Test func waitUntilIdleRunsAfterRecordedWork() {
        let scheduler = QueueingCallTrackerScheduler()
        let testDatabase = TestDatabase()
        let sut = makeSUT(testDatabase: testDatabase, scheduler: scheduler)

        var rowsWhenIdle: Int?
        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.tracker.waitUntilIdle {
            rowsWhenIdle = callEntities(in: testDatabase).count
        }
        #expect(rowsWhenIdle == nil)

        scheduler.runAll()

        #expect(rowsWhenIdle == 1)
    }

    // MARK: - Closing

    @Test func closingWritesOneMessageInTheSameSave() throws {
        let testDatabase = TestDatabase()
        let writer = CallSystemMessageWriter(entityManager: testDatabase.entityManager, isRunningForScreenshots: false)
        let sut = makeSUT(testDatabase: testDatabase, writer: writer)

        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.clock.now = t0.addingTimeInterval(20)
        sut.tracker.record(hangup(callID: 1), origin: .received)

        let entity = try #require(callEntities(in: testDatabase).first)
        #expect(entity.record.outcome == .missed)

        #expect(systemMessageTypes(in: testDatabase) == [.callMissed])

        let saved = try #require(sut.delegate.saved.first)
        #expect(sut.delegate.saved.count == 1)
        #expect(saved.callID == 1)
        #expect(saved.contactIdentity == peer)
        #expect(saved.isUnread)
        #expect(saved.systemMessageObjectID.isTemporaryID == false)
        #expect(saved.conversationObjectID.isTemporaryID == false)
    }

    @Test func closureCarriesFactsToTheWriter() throws {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1), origin: .reflectedOutgoing)
        sut.clock.now = t0.addingTimeInterval(5)
        sut.tracker.record(answer(callID: 1, action: .call), origin: .received)
        sut.clock.now = t0.addingTimeInterval(65)
        sut.tracker.record(hangup(callID: 1), origin: .reflectedOutgoing)

        let call = try #require(sut.writer.calls.first)
        #expect(sut.writer.calls.count == 1)
        #expect(call.closure == .init(outcome: .ended, duration: 60, date: t0.addingTimeInterval(65)))
        #expect(call.initiator == .me)
        #expect(call.contactIdentity == peer)
    }

    @Test func offlineBacklogKeepsDurationAndDate() throws {
        let sut = makeSUT()

        // A device that was offline gets the whole call at once
        let offerMessage = offer(callID: 1)
        offerMessage.date = t0
        let acceptMessage = answer(callID: 1, action: .call)
        acceptMessage.date = t0.addingTimeInterval(5)
        let hangupMessage = hangup(callID: 1)
        hangupMessage.date = t0.addingTimeInterval(11)

        sut.clock.now = t0.addingTimeInterval(3000)
        sut.tracker.record(offerMessage, origin: .received)
        sut.tracker.record(acceptMessage, origin: .reflectedOutgoing)
        sut.tracker.record(hangupMessage, origin: .received)

        let call = try #require(sut.writer.calls.first)
        #expect(call.closure == .init(outcome: .ended, duration: 6, date: t0.addingTimeInterval(11)))
    }

    @Test func messageWithoutDateUsesTheClock() throws {
        let sut = makeSUT()

        // Messages this device sends have no date
        sut.tracker.record(offer(callID: 1), origin: .sentHere)

        let entity = try #require(callEntities(in: sut.testDatabase).first)
        #expect(entity.record.firstSeenAt == t0)
    }

    @Test func redeliveredHangupWritesNothing() {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.tracker.record(hangup(callID: 1), origin: .received)
        sut.tracker.record(hangup(callID: 1), origin: .received)
        sut.tracker.record(offer(callID: 1), origin: .received)

        #expect(sut.writer.calls.count == 1)
    }

    // MARK: - Ongoing calls

    @Test func ongoingCallsListOpenCalls() {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.tracker.record(offer(callID: 2, contactIdentity: otherPeer), origin: .sentHere)
        sut.tracker.record(hangup(callID: 1), origin: .received)

        let ongoing = sut.tracker.ongoingCalls()
        #expect(ongoing.map(\.callID) == [2])
        #expect(ongoing.first?.contactIdentity == otherPeer)
        #expect(ongoing.first?.record.state == .offered)
    }

    // MARK: - Pruning

    @Test func removesCallsOlderThanTwoWeeks() throws {
        let sut = makeSUT()
        let entityManager = sut.testDatabase.entityManager
        try entityManager.performAndWaitSave {
            let contact = try #require(entityManager.entityFetcher.contactEntity(for: peer))
            for (callID, daysAgo) in [(1, 0), (2, 13), (3, 15), (4, 30)] {
                let call = entityManager.entityCreator.callEntity(contactEntity: contact)
                call.callID = NSNumber(value: callID)
                call.date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now)
            }
        }

        sut.tracker.removeCallsOlderThanTwoWeeks()

        let remaining = entityManager.performAndWait {
            (entityManager.entityFetcher.callEntities() ?? []).compactMap { $0.callID?.intValue }.sorted()
        }
        #expect(remaining == [1, 2])
    }

    // MARK: - Expiry

    @Test func unansweredCallSchedulesExpiryCheck() {
        let sut = makeSUT()

        sut.tracker.record(offer(callID: 1), origin: .received)

        #expect(sut.scheduler.scheduled.map(\.date) == [t0.addingTimeInterval(90)])
    }

    @Test func noExpiryBeforeCaughtUp() {
        let sut = makeSUT()
        sut.tracker.record(offer(callID: 1), origin: .received)

        sut.clock.now = t0.addingTimeInterval(90)
        sut.scheduler.fireScheduled()

        #expect(sut.writer.calls.isEmpty)
        #expect(sut.tracker.ongoingCalls().count == 1)
    }

    @Test func expiryWhenChatQueueIsDry() throws {
        let sut = makeSUT()
        sut.tracker.record(offer(callID: 1), origin: .received)

        sut.clock.now = t0.addingTimeInterval(90)
        sut.tracker.chatQueueDry()

        let call = try #require(sut.writer.calls.first)
        #expect(call.closure == .init(outcome: .missed, duration: nil, date: t0.addingTimeInterval(60)))
        #expect(sut.tracker.ongoingCalls().isEmpty)
    }

    @Test func noExpiryBeforeDeadline() {
        let sut = makeSUT()
        sut.tracker.record(offer(callID: 1), origin: .received)

        sut.clock.now = t0.addingTimeInterval(89)
        sut.tracker.chatQueueDry()

        #expect(sut.writer.calls.isEmpty)
    }

    @Test func multiDeviceWaitsForReflectionQueue() {
        let sut = makeSUT(isMultiDeviceEnabled: true)
        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.clock.now = t0.addingTimeInterval(90)

        sut.tracker.chatQueueDry()
        #expect(sut.writer.calls.isEmpty)

        sut.tracker.reflectionQueueDry()
        #expect(sut.writer.calls.count == 1)
    }

    @Test func multiDeviceLeaderAlsoWaitsForChatQueue() {
        let sut = makeSUT(isMultiDeviceEnabled: true, isLeader: true)
        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.clock.now = t0.addingTimeInterval(90)

        sut.tracker.reflectionQueueDry()
        #expect(sut.writer.calls.isEmpty)

        sut.tracker.chatQueueDry()
        #expect(sut.writer.calls.count == 1)
    }

    @Test func multiDeviceNonLeaderOnlyWaitsForReflectionQueue() {
        // A non-leader never gets the chat server's queue, nor its dry signal
        let sut = makeSUT(isMultiDeviceEnabled: true, isLeader: false)
        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.clock.now = t0.addingTimeInterval(90)

        sut.tracker.reflectionQueueDry()

        #expect(sut.writer.calls.count == 1)
    }

    @Test func scheduledCheckExpiresWhileCaughtUp() {
        let sut = makeSUT()
        sut.tracker.chatQueueDry()
        sut.tracker.record(offer(callID: 1), origin: .received)

        sut.clock.now = t0.addingTimeInterval(90)
        sut.scheduler.fireScheduled()

        #expect(sut.writer.calls.count == 1)
    }

    @Test(arguments: [ConnectionState.disconnected, .disconnecting, .connecting, .connected])
    func disconnectStopsExpiry(state: ConnectionState) {
        let sut = makeSUT()
        sut.tracker.chatQueueDry()
        sut.tracker.record(offer(callID: 1), origin: .received)

        sut.tracker.changed(connectionState: state)
        sut.clock.now = t0.addingTimeInterval(90)
        sut.scheduler.fireScheduled()

        #expect(sut.writer.calls.isEmpty)
    }

    @Test func loginKeepsCaughtUp() {
        let sut = makeSUT()
        sut.tracker.chatQueueDry()
        sut.tracker.record(offer(callID: 1), origin: .received)

        sut.tracker.changed(connectionState: .loggedIn)
        sut.clock.now = t0.addingTimeInterval(90)
        sut.scheduler.fireScheduled()

        #expect(sut.writer.calls.count == 1)
    }

    @Test func outgoingCallExpiresAsEnded() throws {
        let sut = makeSUT()
        sut.tracker.record(offer(callID: 1), origin: .reflectedOutgoing)
        sut.clock.now = t0.addingTimeInterval(10)
        sut.tracker.record(ringing(callID: 1), origin: .received)

        sut.clock.now = t0.addingTimeInterval(90)
        sut.tracker.chatQueueDry()

        let call = try #require(sut.writer.calls.first)
        #expect(call.closure == .init(outcome: .ended, duration: nil, date: t0.addingTimeInterval(60)))
        #expect(call.initiator == .me)
    }

    @Test func lateHangupAfterExpiryWritesNothing() {
        let sut = makeSUT()
        sut.tracker.record(offer(callID: 1), origin: .received)
        sut.clock.now = t0.addingTimeInterval(90)
        sut.tracker.chatQueueDry()

        sut.tracker.record(hangup(callID: 1), origin: .received)

        #expect(sut.writer.calls.count == 1)
    }

    // MARK: - Helpers

    private struct SUT {
        let testDatabase: TestDatabase
        let tracker: CallTracker
        let writer: CallSystemMessageWriterMock
        let scheduler: ImmediateCallTrackerScheduler
        let clock: Clock
        let delegate: CallTrackerDelegateMock
    }

    private func makeSUT(
        testDatabase: TestDatabase = TestDatabase(),
        writer: CallSystemMessageWriterProtocol? = nil,
        scheduler trackerScheduler: CallTrackerScheduler? = nil,
        isMultiDeviceEnabled: Bool = false,
        isLeader: Bool = true
    ) -> SUT {
        let entityManager = testDatabase.entityManager
        testDatabase.preparer.save {
            for identity in [peer, otherPeer] {
                testDatabase.preparer.createContact(identity: identity)
            }
        }

        let writerMock = CallSystemMessageWriterMock(wrapped: writer)
        let scheduler = ImmediateCallTrackerScheduler()
        let clock = Clock(now: t0)
        let delegate = CallTrackerDelegateMock()
        let serverConnector = ServerConnectorMock()
        serverConnector.isRolePromotedToLeader = isLeader

        let tracker = CallTracker(
            entityManager: entityManager,
            writer: writerMock,
            scheduler: trackerScheduler ?? scheduler,
            userSettings: UserSettingsMock(enableMultiDevice: isMultiDeviceEnabled),
            serverConnector: serverConnector,
            now: { clock.now }
        )
        tracker.delegate = delegate

        return SUT(
            testDatabase: testDatabase,
            tracker: tracker,
            writer: writerMock,
            scheduler: scheduler,
            clock: clock,
            delegate: delegate
        )
    }

    private func callEntities(in testDatabase: TestDatabase) -> [(identity: String?, record: CallRecord)] {
        let entityManager = testDatabase.entityManager
        return entityManager.performAndWait {
            (entityManager.entityFetcher.callEntities() ?? []).map { ($0.contact?.identity, $0.callRecord) }
        }
    }

    private func systemMessageTypes(in testDatabase: TestDatabase) -> [SystemMessageEntity.SystemMessageEntityType] {
        let entityManager = testDatabase.entityManager
        return entityManager.performAndWait {
            let messages: [SystemMessageEntity] = entityManager.entityFetcher.fetchEntities(
                entityName: "SystemMessage",
                predicate: NSPredicate(format: "conversation.contact.identity == %@", peer)
            ) ?? []
            return messages.compactMap { SystemMessageEntity.SystemMessageEntityType(rawValue: $0.type.intValue) }
        }
    }

    // MARK: Messages

    private func offer(callID: UInt32, contactIdentity: String? = nil) -> VoIPCallOfferMessage {
        let message = VoIPCallOfferMessage(
            offer: nil,
            features: nil,
            isVideoAvailable: false,
            callID: VoIPCallID(callID: callID),
            isOutgoing: false,
            completion: nil
        )
        message.contactIdentity = contactIdentity ?? peer
        return message
    }

    private func answer(callID: UInt32, action: VoIPCallAnswerMessage.MessageAction) -> VoIPCallAnswerMessage {
        let message = VoIPCallAnswerMessage(
            action: action,
            answer: nil,
            rejectReason: action == .reject ? .reject : nil,
            features: nil,
            isVideoAvailable: false,
            isUserInteraction: false,
            callID: VoIPCallID(callID: callID),
            isOutgoing: false,
            completion: nil
        )
        message.contactIdentity = peer
        return message
    }

    private func ringing(callID: UInt32) -> VoIPCallRingingMessage {
        VoIPCallRingingMessage(
            contactIdentity: peer,
            callID: VoIPCallID(callID: callID),
            isOutgoing: false,
            completion: nil
        )
    }

    private func hangup(callID: UInt32, contactIdentity: String? = nil) -> VoIPCallHangupMessage {
        VoIPCallHangupMessage(
            contactIdentity: contactIdentity ?? peer,
            callID: VoIPCallID(callID: callID),
            isOutgoing: false
        )
    }
}

// MARK: - Test doubles

private final class Clock {
    var now: Date

    init(now: Date) {
        self.now = now
    }
}

/// Runs work immediately and keeps scheduled checks until they are fired
private final class ImmediateCallTrackerScheduler: CallTrackerScheduler {
    private(set) var scheduled = [(date: Date, block: () -> Void)]()

    func async(_ block: @escaping () -> Void) {
        block()
    }

    func schedule(at date: Date, _ block: @escaping () -> Void) {
        scheduled.append((date, block))
    }

    func fireScheduled() {
        let due = scheduled
        scheduled.removeAll()
        due.forEach { $0.block() }
    }
}

/// Keeps work until `runAll()`
private final class QueueingCallTrackerScheduler: CallTrackerScheduler {
    private var pending = [() -> Void]()

    func async(_ block: @escaping () -> Void) {
        pending.append(block)
    }

    func schedule(at date: Date, _ block: @escaping () -> Void) { }

    func runAll() {
        while !pending.isEmpty {
            pending.removeFirst()()
        }
    }
}

private final class CallSystemMessageWriterMock: CallSystemMessageWriterProtocol {
    private(set) var calls = [(closure: CallRecord.Closure, initiator: CallRecord.Initiator, contactIdentity: String)]()
    private let wrapped: CallSystemMessageWriterProtocol?

    init(wrapped: CallSystemMessageWriterProtocol?) {
        self.wrapped = wrapped
    }

    func writeSystemMessage(
        for closure: CallRecord.Closure,
        initiator: CallRecord.Initiator,
        contactIdentity: String
    ) -> CallSystemMessageWriter.WrittenMessage? {
        calls.append((closure, initiator, contactIdentity))
        return wrapped?.writeSystemMessage(for: closure, initiator: initiator, contactIdentity: contactIdentity)
    }
}

private final class CallTrackerDelegateMock: CallTrackerDelegate {
    private(set) var saved = [CallTracker.SavedSystemMessage]()

    func callTracker(didSave savedMessage: CallTracker.SavedSystemMessage) {
        saved.append(savedMessage)
    }
}
