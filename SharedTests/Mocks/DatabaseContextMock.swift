import CoreData
import Synchronization
import XCTest
@testable import ThreemaFramework

final class DatabaseContextMock {

    private let mainContext: ThreemaManagedObjectContext
    private let hasPrivateContext: Bool
    /// Created on first access of `current`
    ///
    /// A child context merges every save of `mainContext` on its own queue and blocks a GCD worker thread until the
    /// main queue runs. Tests that never use it would otherwise pile up blocked threads until GCD's thread limit
    /// deadlocks the process.
    private let privateContext = Mutex<ThreemaManagedObjectContext?>(nil)

    init(
        inMemory: Bool = false,
        withChildContextForBackgroundProcess: Bool = false,
        isRemoteSecretEnabled: Bool = false,
        entityCryptoManager: EntityCryptoManager = .shared
    ) {
        if inMemory {
            self.mainContext = Self.inMemoryContext(entityCryptoManager: entityCryptoManager)
            self.hasPrivateContext = false
        }
        else {
            self.mainContext = Self.devNullContext(
                isRemoteSecretEnabled: isRemoteSecretEnabled,
                entityCryptoManager: entityCryptoManager
            )
            self.hasPrivateContext = withChildContextForBackgroundProcess
        }
    }

    /// Get new private database context for background process.
    /// - Parameter mainContext: Parent context for the new private context, its `entityCryptoManager` is shared with
    ///                          the private context
    init(mainContext: ThreemaManagedObjectContext) {
        self.mainContext = mainContext
        self.hasPrivateContext = true
    }

    // The CD in memory persistent store doesn't support derived attributes:
    // "Core Data provided atomic stores do not support derived properties (NSInvalidArgumentException)"
    // Thus the function to create one was removed.

    static var modelURL: URL? = BundleUtil.url(
        forResource: DatabaseManager.databaseModelName,
        withExtension: "momd"
    )

    static func managedObjectModel(name: String) -> NSManagedObjectModel? {
        guard let modelURL = BundleUtil.url(forResource: name, withExtension: "momd") else {
            return nil
        }
        return NSManagedObjectModel(contentsOf: modelURL)
    }

    /// Context in memory, doesn't work with NSBatch... commands (use devNullContext)
    ///
    /// - Parameter entityCryptoManager: Crypto for encrypted fields of objects in the context
    /// - Returns: DB context for testing
    static func inMemoryContext(entityCryptoManager: EntityCryptoManager = .shared) -> ThreemaManagedObjectContext {
        let modelURL = BundleUtil.url(
            forResource: DatabaseManager.databaseModelName,
            withExtension: "momd"
        )
        let managedObjectContext = NSManagedObjectModel(contentsOf: modelURL!)
        let persistentStoreCoordinator = NSPersistentStoreCoordinator(managedObjectModel: managedObjectContext!)
        do {
            try persistentStoreCoordinator.addPersistentStore(
                ofType: NSInMemoryStoreType,
                configurationName: nil,
                at: nil,
                options: nil
            )
        }
        catch {
            fatalError("Adding in memory persistent store failed")
        }

        let context = ThreemaManagedObjectContext(
            concurrencyType: .mainQueueConcurrencyType,
            entityCryptoManager: entityCryptoManager
        )
        context.persistentStoreCoordinator = persistentStoreCoordinator

        return context
    }

    /// Context stored data to /dev/null, works with NSBatch... commands
    /// - Parameters:
    ///   - isRemoteSecretEnabled: Whether to use the encrypted DB model
    ///   - entityCryptoManager: Crypto for encrypted fields of objects in the context
    ///  - Returns: DB context for testing
    private static func devNullContext(
        isRemoteSecretEnabled: Bool,
        entityCryptoManager: EntityCryptoManager
    ) -> ThreemaManagedObjectContext {
        let modelName = isRemoteSecretEnabled ? DatabaseManager.databaseEncryptedModelName : DatabaseManager
            .databaseModelName
        var modelURL = BundleUtil.url(
            forResource: modelName,
            withExtension: "momd"
        )
        // Hack, because of could not load omo file?!?!
        modelURL = modelURL?.appendingPathComponent("ThreemaDataV\(DatabaseManager.databaseModelVersion).mom")
        let managedObjectModel = NSManagedObjectModel(contentsOf: modelURL!)
        let container = NSPersistentContainer(name: "TestData", managedObjectModel: managedObjectModel!)
        container.persistentStoreDescriptions[0].url = URL(fileURLWithPath: "/dev/null")
        container.loadPersistentStores { _, error in
            XCTAssertNil(error)
        }

        let mainContext = ThreemaManagedObjectContext(
            concurrencyType: .mainQueueConcurrencyType,
            entityCryptoManager: entityCryptoManager
        )
        mainContext.persistentStoreCoordinator = container.persistentStoreCoordinator
        mainContext.mergePolicy = NSMergePolicy.overwrite
        mainContext.automaticallyMergesChangesFromParent = true

        return mainContext
    }

    private static func devNullChildContext(parent mainContext: ThreemaManagedObjectContext)
        -> ThreemaManagedObjectContext {
        let childContext = ThreemaManagedObjectContext(
            concurrencyType: .privateQueueConcurrencyType,
            entityCryptoManager: mainContext.entityCryptoManager
        )
        childContext.mergePolicy = NSMergePolicy.mergeByPropertyStoreTrump
        childContext.parent = mainContext
        childContext.automaticallyMergesChangesFromParent = true
        return childContext
    }
}

// MARK: - DatabaseContextProtocol

extension DatabaseContextMock: DatabaseContextProtocol {
    public var main: ThreemaManagedObjectContext {
        mainContext
    }

    public var current: ThreemaManagedObjectContext {
        guard hasPrivateContext else {
            return mainContext
        }

        return privateContext.withLock { context in
            if let context {
                return context
            }
            let newContext = Self.devNullChildContext(parent: mainContext)
            context = newContext
            return newContext
        }
    }
}
