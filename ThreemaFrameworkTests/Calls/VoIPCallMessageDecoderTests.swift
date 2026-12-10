import Foundation
import Testing
@testable import ThreemaFramework

/// Decoded call messages keep the date of their box message
struct VoIPCallMessageDecoderTests {

    private let date = Date(timeIntervalSince1970: 1_000_000)

    @Test func offerKeepsDate() throws {
        let box = BoxVoIPCallOfferMessage()
        box.jsonData = try json(["callId": 1])
        box.date = date

        let message = try #require(
            VoIPCallMessageDecoder.decodeVoIPCallOffer(from: box, receivedAsReflected: false, isOutgoing: false)
        )

        #expect(message.date == date)
    }

    @Test func answerKeepsDate() throws {
        let box = BoxVoIPCallAnswerMessage()
        box.jsonData = try json(["callId": 1, "action": VoIPCallAnswerMessage.MessageAction.call.rawValue])
        box.date = date

        let message = try #require(
            VoIPCallMessageDecoder.decodeVoIPCallAnswer(from: box, receivedAsReflected: false, isOutgoing: false)
        )

        #expect(message.date == date)
    }

    @Test func ringingKeepsDate() throws {
        let box = BoxVoIPCallRingingMessage()
        box.jsonData = try json(["callId": 1])
        box.date = date

        let message = try #require(
            VoIPCallMessageDecoder.decodeVoIPCallRinging(
                from: box,
                contactIdentity: "TESTER01",
                receivedAsReflected: false,
                isOutgoing: false
            )
        )

        #expect(message.date == date)
    }

    @Test func hangupKeepsDate() throws {
        let box = BoxVoIPCallHangupMessage()
        box.jsonData = try json(["callId": 1])
        box.date = date

        let message = try #require(
            VoIPCallMessageDecoder.decodeVoIPCallHangup(
                from: box,
                contactIdentity: "TESTER01",
                receivedAsReflected: false,
                isOutgoing: false
            )
        )

        #expect(message.date == date)
    }

    @Test func iceCandidatesKeepDate() throws {
        let box = BoxVoIPCallIceCandidatesMessage()
        box.jsonData = try json(["callId": 1, "removed": false, "candidates": [Any]()])
        box.date = date

        let message = try #require(
            VoIPCallMessageDecoder.decodeVoIPCallIceCandidates(from: box, receivedAsReflected: false, isOutgoing: false)
        )

        #expect(message.date == date)
    }

    @Test func messagesCreatedHereHaveNoDate() {
        let ringing = VoIPCallRingingMessage(
            contactIdentity: "TESTER01",
            callID: VoIPCallID(callID: 1),
            isOutgoing: true,
            completion: nil
        )

        #expect(ringing.date == nil)
    }

    // MARK: - Helpers

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }
}
