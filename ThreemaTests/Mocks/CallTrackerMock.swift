import Foundation
@testable import ThreemaFramework

final class CallTrackerMock: CallTrackerProtocol {
    /// Every `record` call, including messages without an event (ICE candidates)
    private(set) var recordCalls = 0
    private(set) var recorded = [(event: CallRecord.Event, origin: CallRecord.Origin)]()

    func record(
        _ message: any VoIPCallMessageProtocol,
        origin: CallRecord.Origin,
        fallbackContactIdentity: String?
    ) {
        recordCalls += 1
        if let event = CallRecord.Event(message) {
            recorded.append((event, origin))
        }
    }

    func waitUntilIdle(_ completion: @escaping () -> Void) {
        completion()
    }

    func chatQueueDry() { }

    func reflectionQueueDry() { }

    func ongoingCalls() -> [CallTracker.OngoingCall] {
        []
    }
}
