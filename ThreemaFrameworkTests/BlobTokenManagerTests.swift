import Synchronization
import Testing

@testable import ThreemaFramework

private final class DiscardingBlobTokenObtainTaskCache: BlobTokenObtainTaskCache {
    
    enum SetCalls {
        case `nil`
        case value
    }
    
    var getCalls: Int {
        internalGetCalls.withLock { $0 }
    }
    
    var setCalls: [SetCalls] {
        internalSetCalls.withLock { $0 }
    }
    
    private let internalGetCalls = Mutex<Int>(0)
    private let internalSetCalls = Mutex<[SetCalls]>([])
    
    var task: Task<String, any Error>? {
        get {
            internalGetCalls.withLock {
                $0 += 1
            }
            
            return nil
        }
        set {
            if newValue == nil {
                internalSetCalls.withLock {
                    $0.append(.nil)
                }
            }
            else {
                internalSetCalls.withLock {
                    $0.append(.value)
                }
            }
        }
    }
}

@Suite(.serialized)
struct BlobTokenManagerTests {
    
    enum BlobTokenManagerTestsError: Error {
        case serverAPIMockError
    }
    
    private let testToken = "abcdefgh"
    
    @Test func `Error is thrown if API request fails`() async throws {
        let (throwingBlobTokenManager, _) = makeBlobTokenManager(
            reply: .failure(BlobTokenManagerTestsError.serverAPIMockError)
        )
        
        await #expect(throws: BlobTokenManager.BlobTokenManagerError.requestFailed) {
            try await throwingBlobTokenManager.obtainAuthorizationToken()
        }
    }
    
    @Test func `Not Found error is thrown if API request returns 404`() async throws {
        let notFoundError = NSError(domain: "Test", code: 404)
        let (throwingBlobTokenManager, _) = makeBlobTokenManager(reply: .failure(notFoundError))
        
        await #expect(throws: BlobTokenManager.BlobTokenManagerError.notFound) {
            try await throwingBlobTokenManager.obtainAuthorizationToken()
        }
    }
    
    @Test func `Error is thrown if API reply doesn't contain token`() async throws {
        let (blobTokenManager, _) = makeBlobTokenManager(reply: .success(["Bla": "Blub"]))
        
        await #expect(throws: BlobTokenManager.BlobTokenManagerError.noToken) {
            try await blobTokenManager.obtainAuthorizationToken()
        }
    }
    
    @Test func `Returned authorization string contains prefix and expected token`() async throws {
        let (blobTokenManager, _) = makeBlobTokenManager()
        let expectedPrefix = "ThreemaBlobToken"
        
        let result = try await blobTokenManager.obtainAuthorizationToken()
        
        #expect(result.hasPrefix(expectedPrefix))
        #expect(result.hasSuffix(testToken))
        #expect(result == "\(expectedPrefix) \(testToken)")
    }
    
    @Test func `If expiration is 0 no caching happens`() async throws {
        let (blobTokenManager, serverAPIConnectorMock) = makeBlobTokenManager(reply: .success(
            [
                "token": testToken,
                "expiration": 0,
            ]
        ))
        
        let result1 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result1.hasSuffix(testToken))

        let result2 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result2.hasSuffix(testToken))
        
        #expect(result1 == result2)
        #expect(serverAPIConnectorMock.obtainCalls == 2)
    }
    
    @Test func `If expiration is 1 min no caching happens, because of a caching safety margin`() async throws {
        let (blobTokenManager, serverAPIConnectorMock) = makeBlobTokenManager(reply: .success(
            [
                "token": testToken,
                "expiration": 60,
            ]
        ))
        
        defer {
            await blobTokenManager.resetCachedToken()
        }
        
        let result1 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result1.hasSuffix(testToken))

        let result2 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result2.hasSuffix(testToken))
        
        #expect(serverAPIConnectorMock.obtainCalls == 2)
    }
    
    @Test func `If expiration is 3 min caching happens`() async throws {
        let (blobTokenManager, serverAPIConnectorMock) = makeBlobTokenManager(reply: .success(
            [
                "token": testToken,
                "expiration": 60 * 3,
            ]
        ))
        
        defer {
            await blobTokenManager.resetCachedToken()
        }
        
        let result1 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result1.hasSuffix(testToken))
        
        let result2 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result2.hasSuffix(testToken))
        
        #expect(serverAPIConnectorMock.obtainCalls == 1)
    }
    
    @Test func `After token cache reset a new token is fetched`() async throws {
        let (blobTokenManager, serverAPIConnectorMock) = makeBlobTokenManager(reply: .success(
            [
                "token": testToken,
                "expiration": 60 * 3,
            ]
        ))
        
        defer {
            await blobTokenManager.resetCachedToken()
        }
        
        let result1 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result1.hasSuffix(testToken))
        
        let result2 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result2.hasSuffix(testToken))
        
        await blobTokenManager.resetCachedToken()
        
        let result3 = try await blobTokenManager.obtainAuthorizationToken()
        #expect(result3.hasSuffix(testToken))
        
        #expect(serverAPIConnectorMock.obtainCalls == 2)
    }
    
    @Test func `If multiple instances call at the same time all task should complete and the cache be set to nil again`() async throws {
        let discardingBlobTokenObtainTaskCache = DiscardingBlobTokenObtainTaskCache()
        let (blobTokenManager, serverAPIConnectorMock) = makeBlobTokenManager(
            obtainTaskCache: discardingBlobTokenObtainTaskCache
        )
                
        async let result1 = try blobTokenManager.obtainAuthorizationToken()
        async let result2 = try blobTokenManager.obtainAuthorizationToken()
        async let result3 = try blobTokenManager.obtainAuthorizationToken()
        
        try await #expect(result1.hasSuffix(testToken))
        try await #expect(result2.hasSuffix(testToken))
        try await #expect(result3.hasSuffix(testToken))
                
        #expect(serverAPIConnectorMock.obtainCalls == 3, "Because there is no caching each call should hit the API")
        #expect(
            discardingBlobTokenObtainTaskCache.getCalls == 3,
            "Because there is no caching each call checks for an existing task"
        )
        #expect(
            discardingBlobTokenObtainTaskCache.setCalls.count(where: { $0 == .value }) == 3,
            "Because each call starts a task all of them should try to store their value"
        )
        #expect(
            discardingBlobTokenObtainTaskCache.setCalls.count(where: { $0 == .nil }) == 3,
            "Because each call starts a task all of them should reset the cache"
        )
    }
        
    // MARK: - Helper
    
    private func makeBlobTokenManager(
        reply: Result<[AnyHashable: Any], any Error>? = nil,
        obtainTaskCache: BlobTokenObtainTaskCache = DiscardingBlobTokenObtainTaskCache(),
    ) -> (BlobTokenManager, ServerAPIConnectorMock) {
        let resolvedReply = reply ?? .success(["token": testToken])
        
        let serverAPIConnectorMock = ServerAPIConnectorMock(reply: resolvedReply)
        let blobTokenManager = BlobTokenManager(
            serverAPIConnector: serverAPIConnectorMock,
            myIdentityStore: MyIdentityStoreMock(),
            obtainTaskCache: obtainTaskCache
        )
        
        return (blobTokenManager, serverAPIConnectorMock)
    }
}
