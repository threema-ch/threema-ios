import CocoaLumberjackSwift
import Foundation
import ThreemaFramework

final class WebBlobResponse: WebAbstractMessage {
    
    private let blobManager = BlobManager.shared
    
    var id: String
    var messageID: String
    var type: String
        
    var baseMessage: BaseMessageEntity
    
    init(request: WebBlobRequest, imageMessage: ImageMessageEntity) {
        self.id = request.id
        self.type = request.type
        self.messageID = request.messageID.base64EncodedString(options: NSData.Base64EncodingOptions(rawValue: 0))
        self.baseMessage = imageMessage
        
        let tmpArgs: [AnyHashable: Any?] = ["id": id, "messageId": messageID, "type": type]
        let tmpAck = WebAbstractMessageAcknowledgement(request.requestID, false, nil)
        
        super.init(
            messageType: "response",
            messageSubType: "blob",
            requestID: nil,
            ack: tmpAck,
            args: tmpArgs,
            data: nil
        )
    }
    
    init(request: WebBlobRequest, videoMessageEntity: VideoMessageEntity) {
        self.id = request.id
        self.type = request.type
        self.messageID = request.messageID.base64EncodedString(options: NSData.Base64EncodingOptions(rawValue: 0))
        self.baseMessage = videoMessageEntity
        
        let tmpArgs: [AnyHashable: Any?] = ["id": id, "messageId": messageID, "type": type]
        let tmpAck = WebAbstractMessageAcknowledgement(request.requestID, false, nil)
        
        super.init(
            messageType: "response",
            messageSubType: "blob",
            requestID: nil,
            ack: tmpAck,
            args: tmpArgs,
            data: nil
        )
    }
    
    init(request: WebBlobRequest, audioMessageEntity: AudioMessageEntity) {
        self.id = request.id
        self.type = request.type
        self.messageID = request.messageID.base64EncodedString(options: NSData.Base64EncodingOptions(rawValue: 0))
        self.baseMessage = audioMessageEntity
        
        let tmpArgs: [AnyHashable: Any?] = ["id": id, "messageId": messageID, "type": type]
        let tmpAck = WebAbstractMessageAcknowledgement(request.requestID, false, nil)
        
        super.init(
            messageType: "response",
            messageSubType: "blob",
            requestID: nil,
            ack: tmpAck,
            args: tmpArgs,
            data: nil
        )
    }
    
    init(request: WebBlobRequest, fileMessageEntity: FileMessageEntity) {
        self.id = request.id
        self.type = request.type
        self.messageID = request.messageID.base64EncodedString(options: NSData.Base64EncodingOptions(rawValue: 0))
        self.baseMessage = fileMessageEntity
        
        let tmpArgs: [AnyHashable: Any?] = ["id": id, "messageId": messageID, "type": type]
        let tmpAck = WebAbstractMessageAcknowledgement(request.requestID, false, nil)
        
        super.init(
            messageType: "response",
            messageSubType: "blob",
            requestID: nil,
            ack: tmpAck,
            args: tmpArgs,
            data: nil
        )
    }
    
    func addImage(completion: @escaping () -> Void) {
        Task {
            let result = await syncBlobs()
            switch result {
            case .uploaded, .downloaded:
                let webBlob = makeWebBlob { WebBlob(imageMessageEntity: baseMessage as! ImageMessageEntity) }
                if webBlob.blob != nil {
                    self.data = webBlob.objectDict()
                    self.ack?.success = true
                }
                else {
                    self.ack?.success = false
                    self.ack?.error = "internalError"
                    self.args?.updateValue(self.ack?.error, forKey: "error")
                }
                
            case .failed, .inProgress:
                self.ack?.success = false
                self.ack?.error = "blobDownloadFailed"
                self.args?.updateValue(self.ack?.success, forKey: "success")
                self.args?.updateValue(self.ack?.error, forKey: "error")
            }
            completion()
        }
    }
    
    func addVideo(completion: @escaping () -> Void) {
        Task {
            let result = await syncBlobs()
            switch result {
            case .uploaded, .downloaded:
                let webBlob = makeWebBlob { WebBlob(videoMessageEntity: baseMessage as! VideoMessageEntity) }
                if webBlob.blob != nil {
                    self.data = webBlob.objectDict()
                    self.ack?.success = true
                }
                else {
                    self.ack?.success = false
                    self.ack?.error = "internalError"
                    self.args?.updateValue(self.ack?.error, forKey: "error")
                }
                
            case .failed, .inProgress:
                self.ack?.success = false
                self.ack?.error = "blobDownloadFailed"
                self.args?.updateValue(self.ack?.success, forKey: "success")
                self.args?.updateValue(self.ack?.error, forKey: "error")
            }
            completion()
        }
    }
    
    func addAudio(completion: @escaping () -> Void) {
        Task {
            let result = await syncBlobs()
            switch result {
            case .uploaded, .downloaded:
                let webBlob = makeWebBlob { WebBlob(audioMessageEntity: baseMessage as! AudioMessageEntity) }
                if webBlob.blob != nil {
                    self.data = webBlob.objectDict()
                    self.ack?.success = true
                }
                else {
                    self.ack?.success = false
                    self.ack?.error = "internalError"
                    self.args?.updateValue(self.ack?.error, forKey: "error")
                }
                
            case .failed, .inProgress:
                self.ack?.success = false
                self.ack?.error = "blobDownloadFailed"
                self.args?.updateValue(self.ack?.success, forKey: "success")
                self.args?.updateValue(self.ack?.error, forKey: "error")
            }
            completion()
        }
    }
    
    func addFile(completion: @escaping () -> Void) {
        Task {
            let result = await syncBlobs()
            switch result {
            case .uploaded, .downloaded:
                let webBlob = makeWebBlob { WebBlob(fileMessageEntity: baseMessage as! FileMessageEntity) }
                if webBlob.blob != nil {
                    self.data = webBlob.objectDict()
                    self.ack?.success = true
                }
                else {
                    self.ack?.success = false
                    self.ack?.error = "internalError"
                    self.args?.updateValue(self.ack?.error, forKey: "error")
                }
                
            case .failed, .inProgress:
                self.ack?.success = false
                self.ack?.error = "blobDownloadFailed"
                self.args?.updateValue(self.ack?.success, forKey: "success")
                self.args?.updateValue(self.ack?.error, forKey: "error")
            }
            completion()
        }
    }

    /// `WebBlob` reads Core Data properties of the message, so it's created on the queue of the message's context
    /// instead of the task's thread
    private func makeWebBlob(_ create: () -> WebBlob) -> WebBlob {
        guard let context = baseMessage.managedObjectContext else {
            return create()
        }
        return context.performAndWait(create)
    }

    /// Every outcome has to end in a response, otherwise Threema Web waits for the blob forever
    private func syncBlobs() async -> BlobManagerResult {
        do {
            return try await blobManager.syncBlobsThrows(for: baseMessage.objectID)
        }
        catch BlobManagerError.noteGroupNeedsNoSync {
            // A note group without multi-device never uploads its blobs, the data is only stored locally
            return .uploaded
        }
        catch {
            DDLogError("[Threema Web] Blob sync for message \(messageID) failed: \(error)")
            return .failed
        }
    }
}
