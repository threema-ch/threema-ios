import DataBackup
import FileUtility
import Foundation
import libthreemaSwift
import ThreemaEssentials

/// The ID lives inside the backup, and the app has to be set up for it — its remote secret above all — before the
/// backup's data can be written anywhere. That is what this is for: ``BackupRestoreDataManager`` reads the data in
/// afterwards.
public final class BackupRestoreIdentityManager: BackupRestoreIdentityManagerProtocol {

    // MARK: - Private properties

    private let myIdentityStore: any MyIdentityStoreProtocol
    private let fileUtility: any FileUtilityProtocol
    private let willStoreIdentity: @Sendable () -> Void

    // MARK: - Lifecycle

    /// - Parameters:
    ///   - fileUtility: Reads the backup file. Must not be one that decrypts with the remote secret: the backup is the
    ///     user's own file, encrypted with the recovery key alone.
    ///   - willStoreIdentity: Called right before the identity is stored, which is the first thing of the backup that
    ///     is. A failure before this left the app untouched.
    public init(
        myIdentityStore: any MyIdentityStoreProtocol,
        fileUtility: any FileUtilityProtocol,
        willStoreIdentity: @escaping @Sendable () -> Void = { /* no-op */ }
    ) {
        self.myIdentityStore = myIdentityStore
        self.fileUtility = fileUtility
        self.willStoreIdentity = willStoreIdentity
    }

    // MARK: - Public methods

    public func restoreIdentity(from url: URL, password: String) async throws -> ThreemaIdentity {
        try await Task.detached(priority: .userInitiated) { [self] in
            // `DataRestore` holds its delegate weakly, so this has to stay in scope for the whole pass.
            let delegate = IdentityRestoreDelegate(
                myIdentityStore: myIdentityStore,
                willStoreIdentity: willStoreIdentity
            )

            let dataRestore = DataRestore(
                backupURL: url,
                fileUtility: fileUtility,
                restoreTask: DataBackupRestoreTask(password: password),
                delegate: delegate
            )

            try dataRestore.performUntilIdentityData()

            guard let identity = delegate.identity else {
                throw BackupRestoreIdentityManagerError.missingIdentity
            }

            return identity
        }.value
    }
}

// MARK: - IdentityRestoreDelegate

/// Drives ``BackupRestoreIdentityManager/restoreIdentity(from:password:)``.
///
/// Deliberately never adds providers: without them the restore task cannot advance past the identity, so nothing of
/// the backup can be applied by the pass this serves.
private final class IdentityRestoreDelegate: DataRestoreDelegate {

    private(set) var identity: ThreemaIdentity?

    private let myIdentityStore: any MyIdentityStoreProtocol
    private let willStoreIdentity: @Sendable () -> Void

    init(myIdentityStore: any MyIdentityStoreProtocol, willStoreIdentity: @escaping @Sendable () -> Void) {
        self.myIdentityStore = myIdentityStore
        self.willStoreIdentity = willStoreIdentity
    }

    func dataRestore(
        _ dataRestore: DataRestore,
        didReceiveIdentityData data: libthreemaSwift.IdentityData
    ) throws {
        let identity = try ThreemaIdentity(identity: data.userIdentity)

        willStoreIdentity()
        try restore(identity, from: data)

        self.identity = identity
    }

    func dataRestore(
        _ dataRestore: DataRestore,
        didReceiveStateUpdate update: libthreemaSwift.DataBackupRestoreStateUpdate
    ) {
        // Nothing of the backup is read in this pass, so there is no progress to report
    }

    // MARK: - Private methods

    private func restore(_ identity: ThreemaIdentity, from data: libthreemaSwift.IdentityData) throws {
        let semaphore = DispatchSemaphore(value: 0)
        var restoreError: Error?

        myIdentityStore.restore(fromBackup: identity.rawValue, withSecretKey: data.clientKey) {
            semaphore.signal()
        } onError: { error in
            restoreError = error
            semaphore.signal()
        }

        semaphore.wait()

        if let restoreError {
            throw restoreError
        }

        myIdentityStore.serverGroup = data.cspServerGroup
    }
}
