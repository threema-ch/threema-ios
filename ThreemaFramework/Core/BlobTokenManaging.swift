/// Manage access to the blob token
protocol BlobTokenManaging {
    typealias Token = String
    
    /// Obtain a current blob token needed to authorize blob uploads
    /// - Returns: Blob token to be set in blob upload header
    func obtainAuthorizationToken() async throws -> Token
    
    /// Reset the cache if there is any
    func resetCachedToken() async
}

/// Cache to obtain blob task
protocol BlobTokenObtainTaskCache {
    /// Cached task if there is any
    var task: Task<BlobTokenManaging.Token, any Error>? { get set }
}
