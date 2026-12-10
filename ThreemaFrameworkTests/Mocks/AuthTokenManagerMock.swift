import Synchronization
@testable import ThreemaFramework

final class AuthTokenManagerMock: AuthTokenManagerProtocol {
    
    var obtainCalls: Int {
        internalObtainCalls.withLock { $0 }
    }
    
    private let internalObtainCalls = Mutex<Int>(0)
    
    private let token: Result<String, Error>
        
    init(token: Result<String, Error> = .success("AuthToken1234")) {
        self.token = token
    }
    
    func obtainToken(completionHandler: @escaping AuthTokenCompletionHandler) {
        internalObtainCalls.withLock {
            $0 += 1
        }
        
        switch token {
        case let .success(token):
            completionHandler(token, nil)
        case let .failure(error):
            completionHandler(nil, error)
        }
    }
    
    func clearCache() {
        // no-op
    }
}
