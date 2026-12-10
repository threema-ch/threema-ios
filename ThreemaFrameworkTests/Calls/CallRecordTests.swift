import Foundation
import Testing
@testable import ThreemaFramework

struct CallRecordTests {

    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    // MARK: - First seen

    @Test func firstSeenFromFirstMessage() {
        var record = CallRecord()

        record.apply(.ringing, from: .sentHere, at: t0)
        record.apply(.offer, from: .received, at: t0.addingTimeInterval(1))

        #expect(record.firstSeenAt == t0)
    }

    @Test func firstSeenFromClosingMessage() {
        var record = CallRecord()

        record.apply(.hangup, from: .received, at: t0)

        #expect(record.firstSeenAt == t0)
    }

    // MARK: - Initiator

    @Test(arguments: [
        (CallRecord.Origin.sentHere, CallRecord.Initiator.me),
        (.reflectedOutgoing, .me),
        (.received, .peer),
    ])
    func initiatorFromOffer(origin: CallRecord.Origin, expected: CallRecord.Initiator) {
        var record = CallRecord()

        record.apply(.offer, from: origin, at: t0)

        #expect(record.initiator == expected)
    }

    @Test func initiatorFirstOfferWins() {
        var record = CallRecord()

        record.apply(.offer, from: .received, at: t0)
        let change = record.apply(.offer, from: .reflectedOutgoing, at: t0)

        #expect(change == .unchanged)
        #expect(record.initiator == .peer)
    }

    @Test func initiatorUnknownWithoutOffer() {
        var record = CallRecord()

        record.apply(.accept, from: .received, at: t0)

        #expect(record.initiator == .unknown)
    }

    // MARK: - Ringing and answer

    @Test(arguments: [CallRecord.Origin.sentHere, .reflectedOutgoing, .received])
    func ringingFromAnyOriginSetsRingingAt(origin: CallRecord.Origin) {
        var record = CallRecord()

        let change = record.apply(.ringing, from: origin, at: t0)

        #expect(change == .updated)
        #expect(record.ringingAt == t0)
    }

    @Test func firstRingingWins() {
        var record = CallRecord()

        record.apply(.ringing, from: .received, at: t0)
        let change = record.apply(.ringing, from: .received, at: t0.addingTimeInterval(1))

        #expect(change == .unchanged)
        #expect(record.ringingAt == t0)
    }

    @Test(arguments: [CallRecord.Origin.sentHere, .reflectedOutgoing, .received])
    func acceptFromAnyOriginSetsAnsweredAt(origin: CallRecord.Origin) {
        var record = CallRecord()

        record.apply(.accept, from: origin, at: t0)

        #expect(record.answeredAt == t0)
    }

    @Test func firstAcceptWins() {
        var record = CallRecord()

        record.apply(.accept, from: .reflectedOutgoing, at: t0)
        let change = record.apply(.accept, from: .reflectedOutgoing, at: t0.addingTimeInterval(5))

        #expect(change == .unchanged)
        #expect(record.answeredAt == t0)
    }

    // MARK: - State

    @Test func stateProgression() {
        var record = CallRecord()
        #expect(record.state == .unknown)

        record.apply(.offer, from: .sentHere, at: t0)
        #expect(record.state == .offered)

        record.apply(.ringing, from: .received, at: t0)
        #expect(record.state == .ringing)

        record.apply(.accept, from: .received, at: t0)
        #expect(record.state == .answered)

        record.apply(.hangup, from: .sentHere, at: t0)
        #expect(record.state == .ended(.ended))
    }

    @Test func stateIsFurthestFactNotArrivalOrder() {
        var record = CallRecord()

        record.apply(.accept, from: .reflectedOutgoing, at: t0)
        #expect(record.state == .answered)

        record.apply(.ringing, from: .reflectedOutgoing, at: t0)
        record.apply(.offer, from: .received, at: t0)
        #expect(record.state == .answered)
    }

    @Test func stateEndedCarriesOutcome() {
        var record = CallRecord()
        record.apply(.offer, from: .reflectedOutgoing, at: t0)

        record.apply(.reject(reason: .timeout), from: .received, at: t0)

        #expect(record.state == .ended(.rejectedTimeout))
    }

    // MARK: - Any order

    @Test func acceptBeforeOfferKeepsAnsweredAt() {
        var record = CallRecord()

        record.apply(.accept, from: .reflectedOutgoing, at: t0)
        record.apply(.offer, from: .received, at: t0.addingTimeInterval(1))

        #expect(record.answeredAt == t0)
        #expect(record.initiator == .peer)
    }

    /// Every order of offer, ringing and accept. A hangup is not part of it: it closes the record.
    private static let nonTerminalOrders = permutations(of: [
        (CallRecord.Event.offer, CallRecord.Origin.received),
        (.ringing, .sentHere),
        (.accept, .reflectedOutgoing),
    ])

    @Test(arguments: CallRecordTests.nonTerminalOrders)
    func nonTerminalEventsGiveSameFactsInAnyOrder(order: [(CallRecord.Event, CallRecord.Origin)]) {
        var record = CallRecord()

        for (event, origin) in order {
            record.apply(event, from: origin, at: t0)
        }
        record.apply(.hangup, from: .reflectedOutgoing, at: t0.addingTimeInterval(30))

        #expect(record == CallRecord(
            firstSeenAt: t0,
            initiator: .peer,
            ringingAt: t0,
            answeredAt: t0,
            outcome: .ended
        ))
    }

    // MARK: - Replay and finality

    @Test func replayChangesNothing() {
        var record = CallRecord()

        #expect(record.apply(.offer, from: .received, at: t0) == .updated)
        #expect(record.apply(.offer, from: .received, at: t0) == .unchanged)
    }

    @Test(arguments: [
        (CallRecord.Event.offer, CallRecord.Origin.received),
        (.offer, .sentHere),
        (.ringing, .sentHere),
        (.accept, .reflectedOutgoing),
        (.reject(reason: .timeout), .received),
        (.hangup, .received),
    ])
    func closedRecordIgnoresEveryEvent(event: CallRecord.Event, origin: CallRecord.Origin) {
        var record = CallRecord()
        record.apply(.hangup, from: .received, at: t0)
        let closed = record

        #expect(record.apply(event, from: origin, at: t0) == .ignoredClosed)
        #expect(record == closed)
    }

    @Test func closedRecordIgnoresExpiry() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.apply(.hangup, from: .received, at: t0)
        let closed = record

        #expect(record.expire(now: t0.addingTimeInterval(3600)) == .ignoredClosed)
        #expect(record == closed)
    }

    @Test func hangupThenLateOfferStaysClosed() {
        var record = CallRecord()

        record.apply(.hangup, from: .received, at: t0)
        record.apply(.offer, from: .received, at: t0.addingTimeInterval(1))

        #expect(record.outcome == .missed)
        #expect(record.initiator == .unknown)
    }

    @Test func sameHangupTwiceClosesOnce() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)

        let first = record.apply(.hangup, from: .received, at: t0)
        let second = record.apply(.hangup, from: .received, at: t0)

        #expect(first == .closed(.init(outcome: .missed, duration: nil, date: t0)))
        #expect(second == .ignoredClosed)
    }

    // MARK: - Outcomes

    @Test func answeredCallEndedWithDuration() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.apply(.accept, from: .reflectedOutgoing, at: t0.addingTimeInterval(2))

        let end = t0.addingTimeInterval(32)
        let change = record.apply(.hangup, from: .reflectedOutgoing, at: end)

        #expect(change == .closed(.init(outcome: .ended, duration: 30, date: end)))
    }

    @Test func callPlacedByUsAndAnsweredEndedWithDuration() {
        var record = CallRecord()
        record.apply(.offer, from: .reflectedOutgoing, at: t0)
        record.apply(.accept, from: .received, at: t0.addingTimeInterval(3))

        let end = t0.addingTimeInterval(18)
        let change = record.apply(.hangup, from: .received, at: end)

        #expect(change == .closed(.init(outcome: .ended, duration: 15, date: end)))
        #expect(record.initiator == .me)
    }

    @Test func unansweredIncomingCallMissed() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.apply(.ringing, from: .sentHere, at: t0)

        let end = t0.addingTimeInterval(60)
        let change = record.apply(.hangup, from: .received, at: end)

        #expect(change == .closed(.init(outcome: .missed, duration: nil, date: end)))
    }

    @Test func unansweredOutgoingCallEndedWithoutDuration() {
        var record = CallRecord()
        record.apply(.offer, from: .sentHere, at: t0)

        let end = t0.addingTimeInterval(60)
        let change = record.apply(.hangup, from: .sentHere, at: end)

        #expect(change == .closed(.init(outcome: .ended, duration: nil, date: end)))
    }

    @Test func hangupWithoutOfferMissed() {
        var record = CallRecord()

        let change = record.apply(.hangup, from: .received, at: t0)

        #expect(change == .closed(.init(outcome: .missed, duration: nil, date: t0)))
    }

    @Test(arguments: [
        (VoIPCallAnswerMessage.MessageRejectReason.reject, CallRecord.Outcome.rejected),
        (.timeout, .rejectedTimeout),
        (.unknown, .rejectedUnknown),
        // Deprecated reasons decode as `.reject`
        (.init(rawValue: 1), .rejected),
        (.init(rawValue: 4), .rejected),
        (.init(rawValue: 5), .rejected),
    ])
    func rejectReasons(reason: VoIPCallAnswerMessage.MessageRejectReason, expected: CallRecord.Outcome) {
        var record = CallRecord()
        record.apply(.offer, from: .sentHere, at: t0)

        let change = record.apply(.reject(reason: reason), from: .received, at: t0)

        #expect(change == .closed(.init(outcome: expected, duration: nil, date: t0)))
    }

    @Test func rejectSentHereCloses() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)

        let change = record.apply(.reject(reason: .reject), from: .sentHere, at: t0)

        #expect(change == .closed(.init(outcome: .rejected, duration: nil, date: t0)))
        #expect(record.apply(.reject(reason: .reject), from: .sentHere, at: t0) == .ignoredClosed)
    }

    // MARK: - Expiry

    @Test func unansweredIncomingCallExpiresAsMissed() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)

        #expect(record.expiresAt == t0.addingTimeInterval(90))
        #expect(record.expire(now: t0.addingTimeInterval(89)) == .unchanged)
        #expect(record.isClosed == false)

        let change = record.expire(now: t0.addingTimeInterval(90))

        #expect(change == .closed(.init(outcome: .missed, duration: nil, date: t0.addingTimeInterval(60))))
        #expect(record.state == .ended(.missed))
        #expect(record.expiresAt == nil)
    }

    @Test func expiryUsesFirstSeenNotOffer() {
        var record = CallRecord()
        record.apply(.ringing, from: .sentHere, at: t0)
        record.apply(.offer, from: .received, at: t0.addingTimeInterval(5))

        #expect(record.expiresAt == t0.addingTimeInterval(90))
    }

    @Test func answeredCallNeverExpires() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.apply(.accept, from: .reflectedOutgoing, at: t0.addingTimeInterval(5))

        #expect(record.expiresAt == nil)
        #expect(record.expire(now: t0.addingTimeInterval(3600)) == .unchanged)
        #expect(record.isClosed == false)
    }

    @Test(arguments: [CallRecord.Origin.sentHere, .reflectedOutgoing])
    func unansweredOutgoingCallWithoutRingingExpiresAfterOfferTimeout(origin: CallRecord.Origin) {
        var record = CallRecord()
        record.apply(.offer, from: origin, at: t0)

        #expect(record.expiresAt == t0.addingTimeInterval(90))
        #expect(record.expire(now: t0.addingTimeInterval(89)) == .unchanged)

        let change = record.expire(now: t0.addingTimeInterval(90))

        // Ended without duration, as if the caller had hung up at its timeout
        #expect(change == .closed(.init(outcome: .ended, duration: nil, date: t0.addingTimeInterval(60))))
    }

    @Test func unansweredOutgoingCallExpiresAfterRingingTimeout() {
        var record = CallRecord()
        record.apply(.offer, from: .reflectedOutgoing, at: t0)
        record.apply(.ringing, from: .received, at: t0.addingTimeInterval(20))

        // Ringing at 20 s, caller gives up 50 s later, plus 30 s grace
        #expect(record.expiresAt == t0.addingTimeInterval(100))
        #expect(record.expire(now: t0.addingTimeInterval(99)) == .unchanged)

        let change = record.expire(now: t0.addingTimeInterval(100))

        #expect(change == .closed(.init(outcome: .ended, duration: nil, date: t0.addingTimeInterval(70))))
        #expect(record.state == .ended(.ended))
    }

    @Test func incomingExpiryIgnoresRinging() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.apply(.ringing, from: .sentHere, at: t0.addingTimeInterval(20))

        #expect(record.expiresAt == t0.addingTimeInterval(90))
    }

    @Test func answeredOutgoingCallNeverExpires() {
        var record = CallRecord()
        record.apply(.offer, from: .reflectedOutgoing, at: t0)
        record.apply(.accept, from: .received, at: t0.addingTimeInterval(5))

        #expect(record.expiresAt == nil)
        #expect(record.expire(now: t0.addingTimeInterval(3600)) == .unchanged)
    }

    @Test func callWithoutOfferNeverExpires() {
        var record = CallRecord()
        record.apply(.ringing, from: .received, at: t0)

        #expect(record.expiresAt == nil)
        #expect(record.expire(now: t0.addingTimeInterval(3600)) == .unchanged)
    }

    @Test func messagesAfterExpiryAreIgnored() {
        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.expire(now: t0.addingTimeInterval(90))

        #expect(record.apply(.accept, from: .reflectedOutgoing, at: t0.addingTimeInterval(91)) == .ignoredClosed)
        #expect(record.apply(.hangup, from: .received, at: t0.addingTimeInterval(92)) == .ignoredClosed)
        #expect(record.outcome == .missed)
    }

    // MARK: - Mapping from messages

    @Test func eventFromMessages() {
        let callID = VoIPCallID(callID: 1)

        let offer = VoIPCallOfferMessage(
            offer: nil,
            features: nil,
            isVideoAvailable: false,
            callID: callID,
            isOutgoing: false,
            completion: nil
        )
        let accept = answer(action: .call, rejectReason: nil, callID: callID)
        let reject = answer(action: .reject, rejectReason: .timeout, callID: callID)
        let rejectWithoutReason = answer(action: .reject, rejectReason: nil, callID: callID)
        let ringing = VoIPCallRingingMessage(
            contactIdentity: "ECHOECHO",
            callID: callID,
            isOutgoing: false,
            completion: nil
        )
        let ice = VoIPCallIceCandidatesMessage(
            removed: false,
            candidates: [],
            callID: callID,
            isOutgoing: false,
            completion: nil
        )
        let hangup = VoIPCallHangupMessage(
            contactIdentity: "ECHOECHO",
            callID: callID,
            isOutgoing: false
        )

        #expect(CallRecord.Event(offer) == .offer)
        #expect(CallRecord.Event(accept) == .accept)
        #expect(CallRecord.Event(reject) == .reject(reason: .timeout))
        #expect(CallRecord.Event(rejectWithoutReason) == .reject(reason: .unknown))
        #expect(CallRecord.Event(ringing) == .ringing)
        #expect(CallRecord.Event(ice) == nil)
        #expect(CallRecord.Event(hangup) == .hangup)
    }

    @Test func inboundOrigin() {
        let callID = VoIPCallID(callID: 1)

        let reflectedOutgoing = VoIPCallHangupMessage(
            contactIdentity: "ECHOECHO",
            callID: callID,
            receivedAsReflected: true,
            isOutgoing: true
        )
        let reflectedIncoming = VoIPCallHangupMessage(
            contactIdentity: "ECHOECHO",
            callID: callID,
            receivedAsReflected: true,
            isOutgoing: false
        )
        let direct = VoIPCallHangupMessage(
            contactIdentity: "ECHOECHO",
            callID: callID,
            receivedAsReflected: false,
            isOutgoing: false
        )

        #expect(CallRecord.Origin(inbound: reflectedOutgoing) == .reflectedOutgoing)
        #expect(CallRecord.Origin(inbound: reflectedIncoming) == .received)
        #expect(CallRecord.Origin(inbound: direct) == .received)
    }

    // MARK: - Helpers

    private func answer(
        action: VoIPCallAnswerMessage.MessageAction,
        rejectReason: VoIPCallAnswerMessage.MessageRejectReason?,
        callID: VoIPCallID
    ) -> VoIPCallAnswerMessage {
        VoIPCallAnswerMessage(
            action: action,
            answer: nil,
            rejectReason: rejectReason,
            features: nil,
            isVideoAvailable: false,
            isUserInteraction: false,
            callID: callID,
            isOutgoing: false,
            completion: nil
        )
    }

    private static func permutations<T>(of elements: [T]) -> [[T]] {
        guard elements.count > 1 else {
            return [elements]
        }
        return elements.indices.flatMap { index -> [[T]] in
            var rest = elements
            let element = rest.remove(at: index)
            return permutations(of: rest).map { [element] + $0 }
        }
    }
}
