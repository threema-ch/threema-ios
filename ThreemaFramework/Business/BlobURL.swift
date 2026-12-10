import CocoaLumberjackSwift
import Foundation

protocol BlobURLProtocol: AnyObject {
    func download(blobID: Data, origin: BlobOrigin, completionHandler: @escaping (URL?, Error?) -> Void)
    func upload(
        origin: BlobOrigin,
        setPersistParam: Bool,
        completionHandler: @escaping (URL?, String?, Error?) -> Void
    )
    func done(blobID: Data, origin: BlobOrigin, completionHandler: @escaping (URL?, Error?) -> Void)
    func done(blobID: Data, origin: BlobOrigin) async throws -> URL?
    func resetCaches()
}

private final class OnPremUploadTokenFallback {
    private let timeout: TimeInterval
    private var enabledUntil: Date?
    
    init(timeout: TimeInterval) {
        self.timeout = timeout
    }
    
    var enabled: Bool {
        set {
            if newValue {
                enabledUntil = .now.advanced(by: timeout)
            }
            else {
                enabledUntil = nil
            }
        }
        get {
            guard let currentEnabledUntil = enabledUntil else {
                return false
            }
            
            guard currentEnabledUntil > .now else {
                enabledUntil = nil
                return false
            }
            
            return true
        }
    }
}

final class BlobURL: NSObject, BlobURLProtocol {
    
    enum BlobURLError: Error {
        case fallbackNotSupported
        case emptyToken
        case timeout
    }
    
    private let serverConnector: any ServerConnectorProtocol
    private let serverInfoProvider: any ServerInfoProvider
    private let blobTokenManager: any BlobTokenManaging
    private let legacyAuthTokenManager: any AuthTokenManagerProtocol
    private let userSettings: any UserSettingsProtocol
    private let appFlavorService: any AppFlavorServiceProtocol
    private let queue: DispatchQueue
    
    // Barrier used to ensure that upload token fetching is only accessed by one thread at the time
    private let uploadTokenBarrier = DispatchSemaphore(value: 1)
    private var uploadTokenBarrierTimeout: DispatchTime {
        .now().advanced(by: uploadTokenWaitingTimeout)
    }

    private let uploadTokenWaitingTimeout: DispatchTimeInterval
    
    // Queue to dispatch token fetching on and prevent a semaphore deadlock
    private let backgroundQueue = DispatchQueue(label: "ch.threema.BlobURL.backgroundQueue", qos: .background)
    
    // On (Custom) OnPrem we might fall back to a legacy token. If this is detected we cache this information for a
    // certain amount of time
    private let onPremUploadTokenFallback: OnPremUploadTokenFallback
    
    // MARK: - Lifecycle
    
    /// Create new BlobURL
    ///
    /// - Parameters:
    ///   - serverConnector: Server connector to use
    ///   - serverInfoProvider: Server info provider to use
    ///   - blobTokenManager: Blob token manager to use
    ///   - legacyAuthTokenManager: Auth token manager to use (this is only used for OnPrem fallback to fetch upload
    ///                             token)
    ///   - userSettings: User settings to use
    ///   - appFlavorService: App flavor service to use
    ///   - queue: Queue to run completion handlers on
    ///   - uploadTokenWaitingTimeout: Waiting time to start fetching upload token. Only modify for testing
    ///   - onPremFallbackTimeout: Time OnPrem fallback is cached. Only modify for testing
    init(
        serverConnector: any ServerConnectorProtocol,
        serverInfoProvider: any ServerInfoProvider,
        blobTokenManager: any BlobTokenManaging,
        legacyAuthTokenManager: any AuthTokenManagerProtocol,
        userSettings: any UserSettingsProtocol,
        appFlavorService: any AppFlavorServiceProtocol,
        queue: DispatchQueue = .main,
        uploadTokenWaitingTimeout: DispatchTimeInterval = .seconds(60),
        onPremFallbackTimeout: TimeInterval = 60 * 10, // 10 min
    ) {
        self.serverConnector = serverConnector
        self.serverInfoProvider = serverInfoProvider
        self.blobTokenManager = blobTokenManager
        self.legacyAuthTokenManager = legacyAuthTokenManager
        self.userSettings = userSettings
        self.appFlavorService = appFlavorService
        self.queue = queue
        
        self.uploadTokenWaitingTimeout = uploadTokenWaitingTimeout
        self.onPremUploadTokenFallback = OnPremUploadTokenFallback(timeout: onPremFallbackTimeout)
    }
    
    @objc convenience init(
        serverConnector: any ServerConnectorProtocol,
        userSettings: any UserSettingsProtocol,
        queue: DispatchQueue?
    ) {
        self.init(
            serverConnector: serverConnector,
            serverInfoProvider: ServerInfoProviderFactory.makeServerInfoProvider(),
            blobTokenManager: BlobTokenManager(
                serverAPIConnector: ServerAPIConnector(),
                myIdentityStore: MyIdentityStore.shared()
            ),
            legacyAuthTokenManager: AuthTokenManager.shared(),
            userSettings: userSettings,
            appFlavorService: AppFlavorService(),
            queue: queue ?? .main
        )
    }
    
    @objc convenience init(
        serverConnector: any ServerConnectorProtocol,
        userSettings: any UserSettingsProtocol
    ) {
        self.init(
            serverConnector: serverConnector,
            serverInfoProvider: ServerInfoProviderFactory.makeServerInfoProvider(),
            blobTokenManager: BlobTokenManager(
                serverAPIConnector: ServerAPIConnector(),
                myIdentityStore: MyIdentityStore.shared()
            ),
            legacyAuthTokenManager: AuthTokenManager.shared(),
            userSettings: userSettings,
            appFlavorService: AppFlavorService()
        )
    }
    
    // MARK: - Actions
    
    func download(blobID: Data, origin: BlobOrigin, completionHandler: @escaping (URL?, Error?) -> Void) {
        genericBlobURL(blobID: blobID, origin: origin) {
            $0.downloadURL
        } completionHandler: { url, error in
            self.queue.async {
                completionHandler(url, error)
            }
        }
    }
    
    func upload(
        origin: BlobOrigin,
        setPersistParam: Bool,
        completionHandler: @escaping (URL?, String?, Error?) -> Void
    ) {
        let persistBlob: Int = {
            if setPersistParam {
                if origin == .public {
                    return 1
                }
                else {
                    DDLogWarn("Blob persist parameter cannot be enabled if scope is local")
                }
            }
            return 0
        }()
        
        genericBlobURL(blobID: nil, origin: origin) { blobServerInfo -> String in
            blobServerInfo.uploadURL.replacingOccurrences(of: "{persistBlob}", with: String(persistBlob))
        } completionHandler: { url, error in
            if error != nil {
                self.queue.async {
                    completionHandler(nil, nil, error)
                }
                return
            }
            
            // Move this to a separate queue such that the semaphore inside `obtainBlobUploadToken` can't block the
            // main queue
            self.backgroundQueue.async {
                self.obtainBlobUploadToken { token, err in
                    if let err {
                        self.queue.async {
                            completionHandler(nil, nil, err)
                        }
                    }
                    else {
                        self.queue.async {
                            completionHandler(url, token, nil)
                        }
                    }
                }
            }
        }
    }
    
    func done(blobID: Data, origin: BlobOrigin, completionHandler: @escaping (URL?, Error?) -> Void) {
        genericBlobURL(blobID: blobID, origin: origin) {
            $0.doneURL
        } completionHandler: { url, error in
            self.queue.async {
                completionHandler(url, error)
            }
        }
    }
    
    func done(blobID: Data, origin: BlobOrigin) async throws -> URL? {
        try await withCheckedThrowingContinuation { continuation in
            self.done(blobID: blobID, origin: origin) { url, error in
                
                guard error == nil, let url else {
                    continuation.resume(throwing: error!)
                    return
                }
                continuation.resume(returning: url)
            }
        }
    }
        
    func resetCaches() {
        Task {
            await blobTokenManager.resetCachedToken()
        }
        legacyAuthTokenManager.clearCache()
    }
    
    // MARK: - Helper
    
    private func genericBlobURL(
        blobID: Data?,
        origin: BlobOrigin,
        extractURL: @escaping (BlobServerInfo) -> String,
        completionHandler: @escaping (URL?, Error?) -> Void
    ) {
        if let deviceGroupKeys = serverConnector.deviceGroupKeys,
           let deviceID = serverConnector.deviceID,
           let deviceGroupID = NaClCrypto.shared()?.derivePublicKey(fromSecretKey: deviceGroupKeys.dgpk) {
            
            serverInfoProvider.mediatorServer(
                deviceGroupIDFirstByteHex: deviceGroupKeys.deviceGroupIDFirstByteHex
            ) { mediatorServerInfo, err in
                if mediatorServerInfo == nil {
                    completionHandler(nil, err)
                    return
                }
                
                let url = self.substituteBlobID(
                    url: self.substituteDeviceID(
                        url: self.substituteOrigin(url: extractURL(mediatorServerInfo!.blob), with: origin),
                        deviceID: deviceID,
                        deviceGroupID: deviceGroupID
                    ),
                    blobID: blobID
                )
                
                DDLogDebug("Blob mirror URL: \(url.absoluteString)")
                
                completionHandler(url, nil)
            }
        }
        else {
            serverInfoProvider.blobServer(ipv6: userSettings.enableIPv6) { blobServerInfo, err in
                if blobServerInfo == nil {
                    completionHandler(nil, err)
                    return
                }
                
                let url = self.substituteBlobID(url: extractURL(blobServerInfo!), blobID: blobID)
                
                DDLogDebug("Blob server URL: \(url.absoluteString)")
                
                completionHandler(url, nil)
            }
        }
    }
    
    private func getBlobIDHex(_ blobID: Data) -> (blobIDHex: String, blobFirstByteHex: String) {
        let blobIDHex: String = blobID.hexString
        let blobFirstByteHex = String(blobIDHex[...blobIDHex.index(blobIDHex.startIndex, offsetBy: 1)])
        
        return (blobIDHex, blobFirstByteHex)
    }
    
    private func substituteBlobID(url: String, blobID: Data?) -> URL {
        if let blobID {
            let idHex = getBlobIDHex(blobID)
            return URL(
                string: url.replacingOccurrences(of: "{blobIdPrefix}", with: idHex.blobFirstByteHex)
                    .replacingOccurrences(of: "{blobId}", with: idHex.blobIDHex)
            )!
        }
        else {
            return URL(string: url)!
        }
    }
    
    private func substituteDeviceID(url: String, deviceID: Data, deviceGroupID: Data) -> String {
        url.replacingOccurrences(of: "{deviceId}", with: deviceID.hexString)
            .replacingOccurrences(of: "{deviceGroupId}", with: deviceGroupID.hexString)
    }
    
    private func substituteOrigin(url: String, with origin: BlobOrigin) -> String {
        userSettings.enableMultiDevice ? url.replacingOccurrences(
            of: "{origin}",
            with: origin.originString
        ) : url
    }
        
    private func obtainBlobUploadToken(completion completionParameter: @escaping (String?, Error?) -> Void) {
        
        // Ensure that only one thread accesses the upload token fetching at the time
        // Otherwise there might be a race with the token fetching. Especially if the OnPrem fallback gets enabled
        let result = uploadTokenBarrier.wait(timeout: uploadTokenBarrierTimeout)
        
        guard result == .success else {
            completionParameter(nil, BlobURLError.timeout)
            return
        }
        
        func completion(token: String?, error: Error?) -> Void {
            uploadTokenBarrier.signal()
            completionParameter(token, error)
        }
        
        Task {
            guard onPremUploadTokenFallback.enabled == false else {
                obtainLegacyOnPremToken(completion: completion(token:error:))
                return
            }
            
            do {
                let token = try await blobTokenManager.obtainAuthorizationToken()
                completion(token: token, error: nil)
            }
            catch BlobTokenManager.BlobTokenManagerError.notFound {
                // Fallback only works for (Custom) OnPrem
                guard appFlavorService.isOnPrem else {
                    onPremUploadTokenFallback.enabled = false
                    completion(token: nil, error: BlobTokenManager.BlobTokenManagerError.notFound)
                    return
                }
                
                onPremUploadTokenFallback.enabled = true
                
                obtainLegacyOnPremToken(completion: completion(token:error:))
            }
            catch {
                completion(token: nil, error: error)
            }
        }
    }
    
    private func obtainLegacyOnPremToken(completion: @escaping (String?, Error?) -> Void) {
        guard appFlavorService.isOnPrem else {
            onPremUploadTokenFallback.enabled = false
            completion(nil, BlobURLError.fallbackNotSupported)
            return
        }
        
        legacyAuthTokenManager.obtainToken { authToken, error in
            if let error {
                self.onPremUploadTokenFallback.enabled = false
                completion(nil, error)
            }
            else if let authToken {
                completion("Token \(authToken)", nil)
            }
            else {
                self.onPremUploadTokenFallback.enabled = false
                completion(nil, BlobURLError.emptyToken)
            }
        }
    }
}
