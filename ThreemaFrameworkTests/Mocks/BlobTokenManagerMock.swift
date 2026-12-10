import Synchronization
@testable import ThreemaFramework

final class BlobTokenManagerMock: BlobTokenManaging {
    
    var obtainCalls: Int {
        internalObtainCalls.withLock { $0 }
    }
    
    private let internalObtainCalls = Mutex<Int>(0)
    
    private let token: Result<String, Error>
    
    init(token: Result<String, Error> = .success("token1234")) {
        self.token = token
    }
    
    func obtainAuthorizationToken() async throws -> String {
        internalObtainCalls.withLock {
            $0 += 1
        }
        
        return try token.get()
    }
    
    func resetCachedToken() async {
        // no-op
    }
}
