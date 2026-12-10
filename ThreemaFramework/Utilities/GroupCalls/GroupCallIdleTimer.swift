import GroupCalls

/// Keeps the screen on for the group call screen through ``IdleTimerManager``
final class GroupCallIdleTimer: GroupCallIdleTimerProtocol, @unchecked Sendable {

    // The only state, isolated to the main actor: that is why the class can be `@unchecked Sendable`
    @MainActor private var claim: IdleTimerClaim?

    @MainActor func keepScreenOn() {
        guard claim == nil else {
            return
        }

        claim = IdleTimerManager.shared.claim(for: "group call")
    }

    @MainActor func allowScreenLock() {
        guard let claim else {
            return
        }

        IdleTimerManager.shared.release(claim)
        self.claim = nil
    }
}
