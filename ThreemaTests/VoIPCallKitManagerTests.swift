import Foundation
import Testing
import ThreemaFramework
@testable import Threema

struct VoIPCallKitManagerTests {

    // MARK: - Waiting for the business layer

    @Test
    func actsImmediatelyWhenTheBusinessLayerIsAlreadyUsable() async {
        let readiness = BusinessLayerReadinessSpy()
        let manager = VoIPCallKitManager(isBusinessLayerUsable: { readiness.isUsable() })

        let becameUsable = await manager.waitForBusinessLayer(callID: VoIPCallID(callID: 42))

        #expect(becameUsable)
        // The app was already running: no reason to delay the action by even one poll
        #expect(readiness.checkCount == 1)
    }

    @Test
    func waitsForACallTriggeredLaunchToBringTheBusinessLayerUp() async {
        let readiness = BusinessLayerReadinessSpy(becomesUsableAfterChecks: 3)
        let manager = VoIPCallKitManager(isBusinessLayerUsable: { readiness.isUsable() })

        let becameUsable = await manager.waitForBusinessLayer(callID: VoIPCallID(callID: 42))

        // The bring-up runs asynchronously, so the first checks legitimately fail
        #expect(becameUsable)
        #expect(readiness.checkCount == 4)
    }

    @Test
    func givesUpWhenTheBusinessLayerNeverBecomesUsable() async {
        let readiness = BusinessLayerReadinessSpy(becomesUsableAfterChecks: .max)
        let manager = VoIPCallKitManager(
            isBusinessLayerUsable: { readiness.isUsable() },
            businessLayerWaitTimeout: 0.3
        )

        let becameUsable = await manager.waitForBusinessLayer(callID: VoIPCallID(callID: 42))

        // CallKit times the action out on its own, so waiting has to end well before that
        #expect(!becameUsable)
        #expect(readiness.checkCount > 1)
    }

    // MARK: - Tracking a call reported from a push

    @Test
    func remembersACallReportedFromAPush() {
        let manager = makeManager()
        let callID = VoIPCallID(callID: 42)

        manager.reportIncomingCall(
            with: callID,
            callPartnerIdentity: "ECHOECHO",
            callPartnerName: "Test Contact",
            ringtoneSound: "default",
            fromPush: true
        ) { _ in }

        // Ringing without the state machine knowing about the call: ending it now is a decline and
        // has to send the reject, which only this tells us
        #expect(manager.reportedRingingCallID?.callID == callID.callID)
    }

    @Test
    func forgetsAReportedCallOnceItEnds() {
        let manager = makeManager()
        let callID = VoIPCallID(callID: 42)

        manager.reportIncomingCall(
            with: callID,
            callPartnerIdentity: "ECHOECHO",
            callPartnerName: "Test Contact",
            ringtoneSound: "default",
            fromPush: true
        ) { _ in }
        manager.endCall(with: callID)

        // Otherwise a later hangup of the same call would be mistaken for a decline
        #expect(manager.reportedRingingCallID == nil)
    }

    // MARK: - CallKit ending an unanswered call

    @Test
    func endRightAfterTheReportIsADecline() {
        let clock = Clock()
        let manager = makeManager(clock: clock)
        let callID = VoIPCallID(callID: 42)
        report(callID, to: manager)

        clock.now = clock.now.addingTimeInterval(1)

        #expect(!manager.isRingTimeout(of: callID))
    }

    @Test
    func endAfterTheRingTimeIsARingTimeout() {
        let clock = Clock()
        let manager = makeManager(clock: clock)
        let callID = VoIPCallID(callID: 42)
        report(callID, to: manager)

        // CallKit ends an unanswered call about 60 s after the report
        clock.now = clock.now.addingTimeInterval(CallTimeouts.incomingRinging)

        #expect(manager.isRingTimeout(of: callID))
    }

    @Test
    func endOfAnotherCallIsNoRingTimeout() {
        let clock = Clock()
        let manager = makeManager(clock: clock)
        report(VoIPCallID(callID: 42), to: manager)

        clock.now = clock.now.addingTimeInterval(CallTimeouts.incomingRinging)

        #expect(!manager.isRingTimeout(of: VoIPCallID(callID: 43)))
    }

    @Test
    func reportOfAnotherCallKeepsTheRingTimeoutOfTheRingingCall() {
        let clock = Clock()
        let manager = makeManager(clock: clock)
        let ringingCallID = VoIPCallID(callID: 42)
        report(ringingCallID, to: manager)

        // A call reported while another one rings is ended right away, because a call is already running
        clock.now = clock.now.addingTimeInterval(10)
        let otherCallID = VoIPCallID(callID: 43)
        report(otherCallID, to: manager)
        manager.endCall(with: otherCallID)

        clock.now = clock.now.addingTimeInterval(CallTimeouts.incomingRinging - 10)

        #expect(manager.isRingTimeout(of: ringingCallID))
    }

    @Test
    func endOfACallForgetsItsReportTime() {
        let clock = Clock()
        let manager = makeManager(clock: clock)
        let callID = VoIPCallID(callID: 42)
        report(callID, to: manager)
        manager.endCall(with: callID)

        clock.now = clock.now.addingTimeInterval(CallTimeouts.incomingRinging)

        #expect(!manager.isRingTimeout(of: callID))
    }

    @Test
    func endWithoutAReportedCallIsNoRingTimeout() {
        let manager = makeManager()

        #expect(!manager.isRingTimeout(of: VoIPCallID(callID: 42)))
    }

    // MARK: - Helpers

    private func makeManager(clock: Clock = Clock()) -> VoIPCallKitManager {
        VoIPCallKitManager(isBusinessLayerUsable: { true }, now: { clock.now })
    }

    private func report(_ callID: VoIPCallID, to manager: VoIPCallKitManager) {
        manager.reportIncomingCall(
            with: callID,
            callPartnerIdentity: "ECHOECHO",
            callPartnerName: "Test Contact",
            ringtoneSound: "default",
            fromPush: true
        ) { _ in }
    }
}

// MARK: - Clock

private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)
}

// MARK: - BusinessLayerReadinessSpy

/// Stands in for the singletons the production readiness check reads.
private final class BusinessLayerReadinessSpy: @unchecked Sendable {

    private(set) var checkCount = 0

    /// How many checks report the business layer as unusable before it comes up.
    private let becomesUsableAfterChecks: Int

    init(becomesUsableAfterChecks: Int = 0) {
        self.becomesUsableAfterChecks = becomesUsableAfterChecks
    }

    func isUsable() -> Bool {
        checkCount += 1
        return checkCount > becomesUsableAfterChecks
    }
}
