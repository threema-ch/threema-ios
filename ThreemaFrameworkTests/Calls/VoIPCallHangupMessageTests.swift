import Foundation
import Testing
@testable import ThreemaFramework

struct VoIPCallHangupMessageTests {

    @Test func encodesOnlyTheCallID() throws {
        let hangup = VoIPCallHangupMessage(
            contactIdentity: "TESTER01",
            callID: VoIPCallID(callID: 42),
            isOutgoing: true
        )

        let json = try #require(
            try JSONSerialization.jsonObject(with: hangup.encodeAsJson()) as? [String: Any]
        )

        #expect(json.keys.sorted() == ["callId"])
        #expect(json["callId"] as? UInt32 == 42)
    }

    @Test func durationOfOlderClientsIsIgnored() {
        let dictionary: [AnyHashable: Any] = ["callId": UInt32(42), "duration": UInt(30)]

        let hangup: VoIPCallHangupMessage = VoIPCallHangupMessage.decodeAsObject(
            dictionary,
            receivedAsReflected: false,
            isOutgoing: false
        )

        #expect(hangup.callID.callID == 42)
        #expect(hangup.isOutgoing == false)
    }
}
