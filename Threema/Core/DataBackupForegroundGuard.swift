import CocoaLumberjackSwift
import ThreemaFramework
import ThreemaMacros
import UIKit
import UserNotifications

/// Runs a local data backup or restore so that the app moving to the background does not interrupt it unnoticed
@MainActor
protocol DataBackupForegroundGuardProtocol {
    /// Runs `operation` and keeps the app in the foreground while it runs
    ///
    /// - Parameter operation: The backup or restore. It has to end soon after it is cancelled.
    /// - Returns: How `operation` ended
    func perform(_ operation: @escaping @MainActor () async -> Void) async -> DataBackupForegroundGuard.Outcome
}

/// Keeps the app in the foreground while a local data backup or restore runs, like an ongoing call or a connected
/// Threema Web session do
///
/// A backup or restore cannot continue once iOS suspended the app, it has to start over. So the screen is kept from
/// locking itself while one runs. If the user leaves the app anyway, it continues for the background time iOS grants.
/// When that runs out, it is cancelled and the user is told with a local notification. The background task ends right
/// away, so the operation may only finish stopping once the app runs again. If iOS grants no background time, the
/// operation continues without it.
@MainActor
final class DataBackupForegroundGuard: DataBackupForegroundGuardProtocol {

    // MARK: - Types

    /// What runs, which picks the texts of the notification shown when it is aborted
    enum Kind {
        case backup
        case restore
    }

    /// How the operation of a ``perform(_:)`` call ended
    enum Outcome {
        /// The operation ended on its own: it completed, failed or was cancelled by its caller
        case finished

        /// The operation was cancelled because the app stayed in the background until its background time ran out
        case abortedInBackground
    }

    /// State of one ``perform(_:)`` call, shared with the expiration handler of its background task
    @MainActor
    private final class Run {
        var isOperationFinished = false
        var isAbortedInBackground = false
        var backgroundTask = UIBackgroundTaskIdentifier.invalid

        /// Ends the background task the first time it is called, by the expiration handler or by ``perform(_:)``
        func endBackgroundTask() {
            guard backgroundTask != .invalid else {
                return
            }

            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }

    // MARK: - Private properties

    private static let backgroundTaskName = "ThreemaDataBackupBackgroundTask"
    private static let abortNotificationIdentifier = "DataBackupAbortedInBackground"

    private let kind: Kind
    private let idleTimerManager: IdleTimerManager

    // MARK: - Lifecycle

    /// - Parameters:
    ///   - kind: What runs, for the notification shown when it is aborted
    ///   - idleTimerManager: Keeps the screen on while the operation runs
    init(kind: Kind, idleTimerManager: IdleTimerManager = .shared) {
        self.kind = kind
        self.idleTimerManager = idleTimerManager
    }

    // MARK: - Internal methods

    func perform(_ operation: @escaping @MainActor () async -> Void) async -> Outcome {
        let run = Run()

        let task = Task {
            await operation()
            run.isOperationFinished = true
        }

        // Taken right away rather than once the app moved to the background, so there is no gap in which iOS can
        // suspend the app. Its time only runs down while the app is in the background.
        run.backgroundTask = UIApplication.shared.beginBackgroundTask(withName: Self.backgroundTaskName) { [self] in
            MainActor.assumeIsolated {
                // Outside the background, iOS calls the handler when it refuses the background task. The user is
                // still in the app, so the run continues and only goes without background time if they leave.
                if UIApplication.shared.applicationState != .background {
                    DDLogWarn("[DataBackup] Background task refused, the \(kind) continues without background time")
                }
                else if !run.isOperationFinished {
                    DDLogNotice("[DataBackup] Background time ran out, cancelling the \(kind)")

                    run.isAbortedInBackground = true
                    task.cancel()
                    postAbortNotification()
                }

                // iOS terminates the app if the task is still running when the handler returns, so it is ended here
                // without waiting for the operation to stop. The notification is requested first, as iOS may suspend
                // the app right after.
                run.endBackgroundTask()
            }
        }

        if run.backgroundTask == .invalid {
            DDLogWarn("[DataBackup] No background task granted, the \(kind) continues without background time")
        }

        let idleTimerClaim = idleTimerManager.claim(for: "local data \(kind)")

        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }

        idleTimerManager.release(idleTimerClaim)

        // Ended last, iOS may suspend the app as soon as it is. Already ended if the background time ran out.
        run.endBackgroundTask()

        return run.isAbortedInBackground ? .abortedInBackground : .finished
    }

    // MARK: - Private methods

    private func postAbortNotification() {
        let content = UNMutableNotificationContent()
        content.title = kind.abortNotificationTitle
        content.body = kind.abortNotificationBody

        if let pushSound = UserSettings.shared().pushSound, pushSound != "none" {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: "\(pushSound).caf"))
        }

        let request = UNNotificationRequest(
            identifier: Self.abortNotificationIdentifier,
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { [kind] error in
            guard let error else {
                return
            }

            // Expected for a restore during onboarding, which asks for notification permission only once it is
            // complete. The failure screen is the only report then.
            if (error as? UNError)?.code == .notificationsNotAllowed {
                DDLogNotice("[DataBackup] Notifications are not allowed, the aborted \(kind) shows only on its screen")
                return
            }

            DDLogError("[DataBackup] Could not post the notification about the aborted \(kind): \(error)")
        }
    }
}

// MARK: - DataBackupForegroundGuard.Kind + Localization

extension DataBackupForegroundGuard.Kind {
    fileprivate var abortNotificationTitle: String {
        switch self {
        case .backup:
            #localize("notification_backup_local_aborted_title")
        case .restore:
            #localize("notification_backup_local_restore_aborted_title")
        }
    }

    fileprivate var abortNotificationBody: String {
        switch self {
        case .backup:
            #localize("notification_backup_local_aborted_body")
        case .restore:
            #localize("notification_backup_local_restore_aborted_body")
        }
    }
}

#if DEBUG
    /// `DataBackupForegroundGuardProtocol` for previews and tests that runs the operation without touching the app,
    /// and can cancel it as if the app had been in the background for too long
    @MainActor
    final class DataBackupForegroundGuardMock: DataBackupForegroundGuardProtocol {

        /// Whether ``perform(_:)`` cancels the operation right away, like the background time running out does
        var abortsInBackground: Bool

        private(set) var performCallCount = 0

        init(abortsInBackground: Bool = false) {
            self.abortsInBackground = abortsInBackground
        }

        func perform(_ operation: @escaping @MainActor () async -> Void) async -> DataBackupForegroundGuard.Outcome {
            performCallCount += 1

            let task = Task {
                await operation()
            }

            if abortsInBackground {
                task.cancel()
            }

            await task.value

            return abortsInBackground ? .abortedInBackground : .finished
        }
    }
#endif
