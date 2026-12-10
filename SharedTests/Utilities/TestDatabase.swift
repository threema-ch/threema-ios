import Foundation
import RemoteSecretProtocolTestHelper
@testable import RemoteSecret
@testable import ThreemaFramework

struct TestDatabase {
    // Just the main context without a private context
    let context: DatabaseContextProtocol
    let backgroundContext: DatabaseContextProtocol

    let preparer: TestDatabasePreparer
    /// Accessing this creates the background child context, see `DatabaseContextMock.current`
    var backgroundPreparer: TestDatabasePreparer {
        TestDatabasePreparer(context: backgroundContext.current)
    }

    let entityManager: EntityManager
    /// Accessing this creates the background child context, see `DatabaseContextMock.current`
    var backgroundEntityManager: EntityManager {
        persistenceManager.backgroundEntityManager
    }

    let remoteSecretCryptoMock: RemoteSecretCryptoMock
    let remoteSecretManagerMock: RemoteSecretManagerMock
    let databaseManagerMock: DatabaseManagerMock

    private let persistenceManager: PersistenceManager

    init(encrypted: Bool = false) {
        let remoteSecretCrypto = try! RemoteSecretCrypto(
            remoteSecret: RemoteSecret(rawValue: Data(repeating: 1, count: 32))
        )
        self.remoteSecretCryptoMock = RemoteSecretCryptoMock(wrapped: remoteSecretCrypto)
        self.remoteSecretManagerMock = RemoteSecretManagerMock(
            isRemoteSecretEnabled: encrypted,
            crypto: remoteSecretCryptoMock
        )

        // Not `EntityCryptoManager.shared`: parallel tests would overwrite its remote secret manager
        self.context = DatabaseContextMock(
            isRemoteSecretEnabled: encrypted,
            entityCryptoManager: EntityCryptoManager(remoteSecretManager: remoteSecretManagerMock)
        )
        self.backgroundContext = DatabaseContextMock(mainContext: context.main)

        self.preparer = TestDatabasePreparer(context: context.main)

        self.databaseManagerMock = DatabaseManagerMock(
            persistentStoreCoordinator: context.main.persistentStoreCoordinator!,
            databaseContext: context,
            backgroundDatabaseContext: backgroundContext
        )

        self.persistenceManager = PersistenceManager(
            databaseManager: databaseManagerMock,
            dirtyObjectManager: DirtyObjectManager(
                databaseManager: databaseManagerMock,
                userDefaults: UserDefaults()
            ),
            remoteSecretManager: remoteSecretManagerMock
        )

        self.entityManager = persistenceManager.entityManager
    }
}
