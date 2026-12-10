import CocoaLumberjackSwift

/// Cache one task as a global value
///
/// Only one task can exist at the same time
private struct StaticBlobTokenObtainTaskCache: BlobTokenObtainTaskCache {
    
    private static var internalTask: Task<BlobTokenManaging.Token, any Error>?
    
    var task: Task<String, any Error>? {
        get {
            Self.internalTask
        }
        set {
            Self.internalTask = newValue
        }
    }
}

/// Cache the token
///
/// - Concurrency: As all code is synchronous this actor should not have a reentrance problem.
/// - Invalidation: Each call checks for expiration and leaves a safety margin
private actor BlobTokenCache {
    
    // The value(s) we're caching
    private var current: (token: BlobTokenManaging.Token, expirationDate: Date)?
    
    // Leave some room for safety
    private let expirationSafetyMargin: TimeInterval = 60
    
    /// Load cached token if there is any and it is still valid
    /// - Returns: Token if there is a valid one
    func get() -> BlobTokenManaging.Token? {
        guard let current else {
            return nil
        }
        
        guard current.expirationDate > .now else {
            self.current = nil
            return nil
        }
        
        return current.token
    }
    
    /// Cache the token if expiration is longer than the safety margin
    /// - Parameters:
    ///   - token: Token to cache
    ///   - expiration: Expiration date
    func set(token: BlobTokenManaging.Token, expiration: TimeInterval) {
        let actualExpiration = expiration - expirationSafetyMargin
        
        guard actualExpiration > 0 else {
            current = nil
            return
        }
        
        current = (token, .now.advanced(by: actualExpiration))
    }
    
    /// Reset cache
    func reset() {
        current = nil
    }
}

/// Manage the access to the blob token
///
/// Obtains a currently valid token from in memory cache or server
final class BlobTokenManager: BlobTokenManaging {
    
    enum BlobTokenManagerError: Error {
        case requestFailed
        case noToken
        case notFound
    }
    
    // Caching
    private static let tokenCache = BlobTokenCache()
    private var obtainTaskCache: BlobTokenObtainTaskCache
    
    // Dependency injection
    private let serverAPIConnector: any ServerAPIConnecting
    private let myIdentityStore: any MyIdentityStoreProtocol
    
    private let authorizationTokenPrefix = "ThreemaBlobToken"
    
    // MARK: - Lifecycle
    
    /// Create new blob token manager
    /// - Parameters:
    ///   - serverAPIConnector: Server API connector to use
    ///   - myIdentityStore: My Identity store to use
    ///   - obtainTaskCache: Cache used for obtain task. Only override for testing
    init(
        serverAPIConnector: any ServerAPIConnecting,
        myIdentityStore: any MyIdentityStoreProtocol,
        obtainTaskCache: any BlobTokenObtainTaskCache? = nil
    ) {
        self.serverAPIConnector = serverAPIConnector
        self.myIdentityStore = myIdentityStore
        self.obtainTaskCache = obtainTaskCache ?? StaticBlobTokenObtainTaskCache()
    }
    
    // MARK: - BlobTokenManaging
    
    func obtainAuthorizationToken() async throws -> Token {
        if let cachedToken = await Self.tokenCache.get() {
            return cachedToken
        }
        
        let currentTask = currentTask()
        
        defer {
            obtainTaskCache.task = nil
        }
        
        return try await currentTask.value
    }
    
    func resetCachedToken() async {
        await Self.tokenCache.reset()
    }
    
    // MARK: - Helper
    
    private func currentTask() -> Task<Token, any Error> {
        if let obtainTask = obtainTaskCache.task {
            return obtainTask
        }
        else {
            let obtainTask = Task {
                try await obtainParseAndCacheToken()
            }
            obtainTaskCache.task = obtainTask
            return obtainTask
        }
    }
    
    /// Obtain, parse and cache a new token form the API endpoint
    ///
    /// - Important: This should only be called once at the same time to prevent hammering the API with requests
    ///
    /// - Returns: Fully composed blob token
    private func obtainParseAndCacheToken() async throws -> Token {
        let reply = try await obtainBlobCredentials()
        
        // Note: Parsing to a `Decodable` type is currently not possible, because the server API connector already
        // decodes the JSON
        
        guard let rawToken = reply["token"] as? String else {
            throw BlobTokenManagerError.noToken
        }
        
        let token = "\(authorizationTokenPrefix) \(rawToken)"
        
        // According to the API documentation `expiration` should always be set. To be on the safe side we check for it
        // and only cache the token if it expires in the future
        if let expiration = reply["expiration"] as? Int, expiration > 0 {
            await Self.tokenCache.set(token: token, expiration: TimeInterval(expiration))
        }
        
        return token
    }
    
    private func obtainBlobCredentials() async throws -> [AnyHashable: Any] {
        do {
            return try await serverAPIConnector.obtainBlobCredentials(store: myIdentityStore)
        }
        catch {
            DDLogError("Failed to obtain authorization token: \(error)")
            if (error as NSError).code == 404 {
                // This can happen if OnPrem hasn't implemented the new token end-point
                throw BlobTokenManagerError.notFound
            }
            else {
                throw BlobTokenManagerError.requestFailed
            }
        }
    }
}
