import Foundation

/// Keeps the screen from locking while the group call screen is shown
///
/// The app shares its idle timer between several features, so the group call must not set it directly: ending the
/// call would turn auto-lock back on for all of them.
public protocol GroupCallIdleTimerProtocol: Sendable {
    /// Keeps the screen on until ``allowScreenLock()``. Does nothing if it is kept on already.
    @MainActor func keepScreenOn()

    /// Ends ``keepScreenOn()``. The screen locks again unless another feature keeps it on.
    @MainActor func allowScreenLock()
}
