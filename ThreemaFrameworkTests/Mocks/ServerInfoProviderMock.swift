import Foundation
@testable import ThreemaFramework

final class ServerInfoProviderMock: ServerInfoProvider {
    let baseURLString: String
    let error: Error?

    /// Returned by `domains(completionHandler:)`, if `nil` no additional domains are returned
    var domainsConfig: [Domain]? {
        get {
            localConfig
        }
        set {
            var config = Domain.defaultConfig
            if let newValue, !newValue.isEmpty {
                config.append(contentsOf: newValue)
            }
            self.localConfig = config
        }
    }

    var localConfig: [Domain]?

    init(baseURLString: String, domainsConfig: [Domain]? = nil, error: any Error? = nil) {
        self.baseURLString = baseURLString
        self.error = error
        self.domainsConfig = domainsConfig
    }

    func chatServer(ipv6: Bool, completionHandler: @escaping (ChatServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func directoryServer(ipv6: Bool, completionHandler: @escaping (DirectoryServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func blobServer(ipv6: Bool, completionHandler: @escaping (BlobServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        let info = BlobServerInfo(
            downloadURL: baseURLString.appending("/download/{blobId}"),
            uploadURL: baseURLString.appending("/upload/"),
            doneURL: baseURLString.appending("/done/{blobId}")
        )
        completionHandler(info, nil)
    }

    func workServer(ipv6: Bool, completionHandler: @escaping (WorkServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }
    
    func workBaseServer(completionHandler: @escaping (ThreemaFramework.WorkServerInfo?, (any Error)?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func avatarServer(ipv6: Bool, completionHandler: @escaping (AvatarServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func safeServer(ipv6: Bool, completionHandler: @escaping (SafeServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func mediatorServer(
        deviceGroupIDFirstByteHex: String,
        completionHandler: @escaping (MediatorServerInfo?, Error?) -> Void
    ) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func webServer(ipv6: Bool, completionHandler: @escaping (WebServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func rendezvousServer(completionHandler: @escaping (ThreemaFramework.RendezvousServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func domains(completionHandler: @escaping ([Domain]?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(localConfig, nil)
    }
    
    func mapsServer(completionHandler: @escaping (MapsServerInfo?, Error?) -> Void) {
        if let error {
            completionHandler(nil, error)
            return
        }
        
        completionHandler(nil, nil)
    }

    func doRecovery() async throws {
        if let error {
            throw error
        }
    }
}
