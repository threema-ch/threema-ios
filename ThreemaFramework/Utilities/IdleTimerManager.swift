import CocoaLumberjackSwift
import Foundation

/// The one owner of the app's idle timer, which locks the screen after the Auto-Lock delay
///
/// iOS has a single flag for the whole app, `UIApplication.isIdleTimerDisabled`. Each feature that needs the screen
/// to stay on holds a claim while it does, and the flag is set as long as any claim is held. So a feature that ends
/// cannot turn auto-lock back on while another one still needs the screen, e.g. a group call that ends during a local
/// data backup.
@MainActor
public final class IdleTimerManager {

    // MARK: - Public properties

    public static let shared = IdleTimerManager()

    /// Whether any feature keeps the screen on
    public var isScreenKeptOn: Bool {
        !claims.isEmpty
    }

    // MARK: - Private properties

    /// What each claim keeps the screen on for, for the log
    private var claims = [UUID: String]()

    private var setIdleTimerDisabled: ((Bool) -> Void)?

    // MARK: - Lifecycle

    init() { }

    // MARK: - Public methods

    /// Lets the manager set the idle timer of the app
    ///
    /// The app calls this at launch, as the framework is also used by app extensions, which have no
    /// `UIApplication.shared`. Claims taken before are applied right away.
    public func connect(setIdleTimerDisabled: @escaping (Bool) -> Void) {
        self.setIdleTimerDisabled = setIdleTimerDisabled
        setIdleTimerDisabled(isScreenKeptOn)
    }

    /// Keeps the screen on until the returned claim is released
    ///
    /// - Parameter reason: What the screen is kept on for, for the log
    public func claim(for reason: String) -> IdleTimerClaim {
        let claim = IdleTimerClaim()
        claims[claim.id] = reason
        DDLogInfo("[IdleTimer] Screen kept on for \(reason) (\(claims.count) claims)")
        apply()
        return claim
    }

    /// Ends `claim`. Releasing it again does nothing.
    public func release(_ claim: IdleTimerClaim) {
        guard let reason = claims.removeValue(forKey: claim.id) else {
            return
        }

        DDLogInfo("[IdleTimer] Screen no longer kept on for \(reason) (\(claims.count) claims)")
        apply()
    }

    // MARK: - Private methods

    private func apply() {
        setIdleTimerDisabled?(isScreenKeptOn)
    }
}

/// A feature's hold on the screen, see ``IdleTimerManager``
public struct IdleTimerClaim: Hashable, Sendable {
    fileprivate let id = UUID()
}
