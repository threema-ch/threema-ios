import Foundation
import RemoteSecretProtocol
import ThreemaFramework
import UIKit

// MARK: - SetupApp

/// Migration steps that have to run once an identity is available, both on a normal launch and at the end of
/// onboarding.
///
/// The remote secret and keychain setup that used to live here is now owned by `RemoteSecretResolver`.
enum SetupApp {

    /// Runs the database, files and app migrations
    ///
    /// Runs synchronously on the main thread on purpose: nothing else may run before all migrations are complete. If
    /// set, `progressPresenter` shows one step for the database migration (including the import of a repaired
    /// database) and one for each step counted by `AppMigration.pendingStepCount(userSettings:)`. Auto-lock is off
    /// while any step runs.
    ///
    /// - Returns: Business injector created after the database migration and used for the app migration
    @MainActor static func runMigrationsIfNeeded(
        remoteSecretManager: RemoteSecretManagerProtocol,
        progressPresenter: (any MigrationProgressPresenting)?
    ) throws -> BusinessInjector {
        let databaseManager = AppLaunchManager.shared
            .initializeDatabaseManager(remoteSecretManager: remoteSecretManager)

        #if DEBUG
            AppLaunchManager.shared.importOldVersionDatabase(databaseManager: databaseManager)
        #endif

        let isRepairedDatabaseImportRequired = AppLaunchManager.shared.isRepairedDatabaseImportRequired
        let isDatabaseStepPending = try isRepairedDatabaseImportRequired
            || AppLaunchManager.shared.isDatabaseMigrationRequired(databaseManager: databaseManager)
        let runsAppMigration = AppSetup.hasPreexistingDatabaseFile

        let totalSteps = (isDatabaseStepPending ? 1 : 0)
            + (runsAppMigration ? AppMigration.pendingStepCount(userSettings: UserSettings.shared()) : 0)

        let progress = MigrationProgress(totalSteps: totalSteps, presenter: progressPresenter)
        progress.begin()
        defer {
            progress.end()
        }

        if isRepairedDatabaseImportRequired {
            try AppLaunchManager.shared.importRepairedDatabase(databaseManager: databaseManager)
        }

        // Checked again, because an imported repaired database might need a migration as well
        if try AppLaunchManager.shared.isDatabaseMigrationRequired(databaseManager: databaseManager) {
            try AppLaunchManager.shared.migrateDatabase(databaseManager: databaseManager)
        }

        if isDatabaseStepPending {
            progress.finishStep()
        }

        let businessInjector = BusinessInjector(remoteSecretManager: remoteSecretManager)

        // TODO: (IOS-6598) Remove dependency on business injector
        if AppLaunchManager.shared.isAppMigrationRequired {
            let appMigration = AppMigration(businessInjector: businessInjector)

            if runsAppMigration {
                try appMigration.run {
                    progress.finishStep()
                }
            }
            else {
                appMigration.updateAppMigrationVersionToLatest()
            }
        }

        return businessInjector
    }
}

// MARK: - MigrationProgress

/// Counts the finished migration steps, shows them on the presenter if set, and turns auto-lock off while steps run
///
/// An auto-lock would send the app to the background in the middle of a step.
@MainActor private final class MigrationProgress {

    private let totalSteps: Int
    private let presenter: (any MigrationProgressPresenting)?
    private var completedSteps = 0
    private var idleTimerClaim: IdleTimerClaim?

    init(totalSteps: Int, presenter: (any MigrationProgressPresenting)?) {
        self.totalSteps = totalSteps
        self.presenter = presenter
    }

    func begin() {
        guard totalSteps > 0 else {
            return
        }

        if idleTimerClaim == nil {
            idleTimerClaim = IdleTimerManager.shared.claim(for: "app migration")
        }
        presenter?.showMigrationProgress(completedSteps: completedSteps, totalSteps: totalSteps)
    }

    func finishStep() {
        completedSteps += 1
        presenter?.showMigrationProgress(completedSteps: completedSteps, totalSteps: totalSteps)
    }

    func end() {
        guard totalSteps > 0 else {
            return
        }

        if let idleTimerClaim {
            IdleTimerManager.shared.release(idleTimerClaim)
            self.idleTimerClaim = nil
        }
        presenter?.hideMigrationProgress()
    }
}
