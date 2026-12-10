import Synchronization

@testable import ThreemaFramework

final class BlobURLMock: BlobURLProtocol {
    
    var resetCachesCalls: Int {
        internalResetCachesCalls.withLock { $0 }
    }
    
    let url: Swift.Result<URL, any Error>
    let token: String
    
    private let internalResetCachesCalls = Mutex<Int>(0)
    
    init(
        url: Swift.Result<URL, any Error> = .success(URL(string: "https://example.com")!),
        token: String = "Token"
    ) {
        self.url = url
        self.token = token
    }
    
    func download(blobID: Data, origin: BlobOrigin, completionHandler: @escaping (URL?, (any Error)?) -> Void) {
        switch url {
        case let .success(url):
            completionHandler(url, nil)
        case let .failure(error):
            completionHandler(nil, error)
        }
    }
    
    func upload(
        origin: BlobOrigin,
        setPersistParam: Bool,
        completionHandler: @escaping (URL?, String?, (any Error)?) -> Void
    ) {
        switch url {
        case let .success(url):
            completionHandler(url, token, nil)
        case let .failure(error):
            completionHandler(nil, nil, error)
        }
    }
    
    func done(blobID: Data, origin: BlobOrigin, completionHandler: @escaping (URL?, (any Error)?) -> Void) {
        switch url {
        case let .success(url):
            completionHandler(url, nil)
        case let .failure(error):
            completionHandler(nil, error)
        }
    }
    
    func done(blobID: Data, origin: BlobOrigin) async throws -> URL? {
        try url.get()
    }
    
    func resetCaches() {
        internalResetCachesCalls.withLock {
            $0 += 1
        }
    }
}
