import Foundation
import Testing
import ThreemaEssentials
@testable import ThreemaFramework

struct VoIPCallSenderTests {

    private let peer = "TESTER01"
    private let callID = VoIPCallID(callID: 1)

    @Test func offerIsRecordedAsSentHere() {
        let (sender, tracker) = makeSUT()

        let offer = VoIPCallOfferMessage(
            offer: nil,
            features: nil,
            isVideoAvailable: false,
            callID: callID,
            isOutgoing: true,
            completion: nil
        )
        offer.contactIdentity = peer
        sender.sendVoIPCall(offer: offer)

        #expect(tracker.recorded.map(\.event) == [.offer])
        #expect(tracker.recorded.map(\.origin) == [.sentHere])
    }

    @Test func answersAreRecordedAsSentHere() {
        let (sender, tracker) = makeSUT()

        sender.sendVoIPCall(answer: answer(action: .call))
        sender.sendVoIPCall(answer: answer(action: .reject))

        #expect(tracker.recorded.map(\.event) == [.accept, .reject(reason: .reject)])
        #expect(tracker.recorded.allSatisfy { $0.origin == .sentHere })
    }

    @Test func ringingIsRecordedAsSentHere() {
        let (sender, tracker) = makeSUT()

        sender.sendVoIPCallRinging(
            ringingMessage: VoIPCallRingingMessage(
                contactIdentity: peer,
                callID: callID,
                isOutgoing: true,
                completion: nil
            )
        )

        #expect(tracker.recorded.map(\.event) == [.ringing])
        #expect(tracker.recorded.map(\.origin) == [.sentHere])
    }

    @Test func hangupIsRecordedAsSentHere() {
        let (sender, tracker) = makeSUT()

        sender.sendVoIPCallHangup(
            hangupMessage: VoIPCallHangupMessage(contactIdentity: peer, callID: callID, isOutgoing: true),
            wait: false
        )

        #expect(tracker.recorded.map(\.event) == [.hangup])
        #expect(tracker.recorded.map(\.origin) == [.sentHere])
    }

    @Test func iceCandidatesAreNotRecorded() {
        let (sender, tracker) = makeSUT()

        let ice = VoIPCallIceCandidatesMessage(
            removed: false,
            candidates: [],
            callID: callID,
            isOutgoing: true,
            completion: nil
        )
        ice.contactIdentity = peer
        sender.sendVoIPCall(iceCandidates: ice)

        #expect(tracker.recordCalls == 0)
    }

    // MARK: - Helpers

    private func makeSUT() -> (VoIPCallSender, CallTrackerMock) {
        let tracker = CallTrackerMock()
        let sender = VoIPCallSender(
            messageSender: MessageSenderMock(),
            myIdentity: ThreemaIdentity("MYIDENTI"),
            isMultiDeviceEnabled: false,
            callTracker: tracker
        )
        return (sender, tracker)
    }

    private func answer(action: VoIPCallAnswerMessage.MessageAction) -> VoIPCallAnswerMessage {
        let answer = VoIPCallAnswerMessage(
            action: action,
            answer: nil,
            rejectReason: action == .reject ? .reject : nil,
            features: nil,
            isVideoAvailable: false,
            isUserInteraction: false,
            callID: callID,
            isOutgoing: true,
            completion: nil
        )
        answer.contactIdentity = peer
        return answer
    }
}
