@testable import GroupCalls

final class MockGroupCallIdleTimer: GroupCallIdleTimerProtocol {
    func keepScreenOn() { }

    func allowScreenLock() { }
}
