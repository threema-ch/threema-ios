import Foundation
import Testing

@testable import Threema

@Suite("Local Backup Restore Cleanup Tests")
struct LocalBackupRestoreCleanupTests {

    @Test func `A cleanup is not pending by default`() throws {
        let sut = try makeSUT()

        #expect(!sut.isPending)
    }

    @Test func `Marking a cleanup as pending persists across instances`() throws {
        let userDefaults = try makeUserDefaults()

        LocalBackupRestoreCleanup(userDefaults: userDefaults).markPending()

        #expect(LocalBackupRestoreCleanup(userDefaults: userDefaults).isPending)
    }

    @Test func `Clearing a pending cleanup removes the mark`() throws {
        let sut = try makeSUT()
        sut.markPending()

        sut.clearPending()

        #expect(!sut.isPending)
    }

    @Test func `Without a pending cleanup nothing is deleted`() throws {
        // Would delete all data of the test host if it ran
        let sut = try makeSUT()

        sut.cleanUpIfPending()

        #expect(!sut.isPending)
    }

    // MARK: - Private methods

    private func makeSUT() throws -> LocalBackupRestoreCleanup {
        try LocalBackupRestoreCleanup(userDefaults: makeUserDefaults())
    }

    private func makeUserDefaults() throws -> UserDefaults {
        let suiteName = "LocalBackupRestoreCleanupTests.\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        userDefaults.removePersistentDomain(forName: suiteName)

        return userDefaults
    }
}
