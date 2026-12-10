import Synchronization

@testable import ThreemaFramework

final class ServerAPIConnectorMock: ServerAPIConnecting {
    
    var obtainCalls: Int {
        internalObtainCalls.withLock { $0 }
    }
    
    private let internalObtainCalls = Mutex<Int>(0)
    
    private let reply: Result<[AnyHashable: Any], any Error>
    
    init(reply: Result<[AnyHashable: Any], any Error> = .success(["token": "abcdefgh"])) {
        self.reply = reply
    }
    
    func obtainBlobCredentials(store: any MyIdentityStoreProtocol) async throws -> [AnyHashable: Any] {
        internalObtainCalls.withLock {
            $0 += 1
        }
        
        return try reply.get()
    }
}
