import CocoaLumberjackSwift
import Foundation

/// Deletes all local data after a local data backup restore failed, crashed or was killed, so the next restore starts
/// in a clean app.
///
/// The restore marks the cleanup as pending right before it stores anything, and only a completed
/// onboarding clears it.
struct LocalBackupRestoreCleanup {

    // MARK: - Private properties

    private static let pendingKey = "LocalBackupRestoreCleanupPending"

    private let userDefaults: UserDefaults

    // MARK: - Lifecycle

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    // MARK: - Internal properties

    /// Whether a restore stored data and has not been completed since
    var isPending: Bool {
        userDefaults.bool(forKey: Self.pendingKey)
    }

    // MARK: - Internal methods

    func markPending() {
        DDLogNotice("[LocalBackupRestore] Cleanup is pending until the restore completes")
        userDefaults.set(true, forKey: Self.pendingKey)
    }

    func clearPending() {
        userDefaults.removeObject(forKey: Self.pendingKey)
    }

    /// Deletes all local data if a restore did not complete. The pending mark is only cleared once everything is
    /// deleted, so an interrupted
    /// cleanup runs again on the next launch.
    func cleanUpIfPending() {
        guard isPending else {
            return
        }

        DDLogNotice("[LocalBackupRestore] Deleting all local data of an incomplete restore")

        DeleteRevokeIdentityManager.deleteLocalDataPreservingSetupFiles()
        AppSetup.registerIfADatabaseFileExists()

        clearPending()
    }
}
