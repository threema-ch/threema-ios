import Foundation

public final class VoIPCallHangupMessage: NSObject {
    public var contactIdentity: String!
    public let callID: VoIPCallID
    public var date: Date?
    public var completion: (() -> Void)?
    
    public let receivedAsReflected: Bool?
    public let isOutgoing: Bool
    
    init(
        callID: VoIPCallID,
        receivedAsReflected: Bool?,
        isOutgoing: Bool,
        completion: (() -> Void)? = nil
    ) {
        self.callID = callID
        self.completion = completion
        self.receivedAsReflected = receivedAsReflected
        self.isOutgoing = isOutgoing
        
        super.init()
    }
    
    public convenience init(
        contactIdentity: String,
        callID: VoIPCallID,
        receivedAsReflected: Bool? = nil,
        isOutgoing: Bool,
        completion: (() -> Void)? = nil
    ) {
        self.init(
            callID: callID,
            receivedAsReflected: receivedAsReflected,
            isOutgoing: isOutgoing,
            completion: completion
        )
        self.contactIdentity = contactIdentity
    }
}

// MARK: - VoIPCallMessageProtocol

extension VoIPCallHangupMessage: VoIPCallMessageProtocol {
    
    enum VoIPCallHangupMessageError: Error {
        case generateJson(error: Error)
    }
        
    public static func decodeAsObject<T>(_ dictionary: [AnyHashable: Any], receivedAsReflected: Bool, isOutgoing: Bool) -> T where T: VoIPCallMessageProtocol {
        // A `duration` from other clients is ignored, `CallTracker` derives it
        let callID = VoIPCallID(callID: dictionary[VoIPCallConstants.callIDKey] as! UInt32)
        
        return VoIPCallHangupMessage(
            callID: callID,
            receivedAsReflected: receivedAsReflected,
            isOutgoing: isOutgoing
        ) as! T
    }
    
    public func encodeAsJson() throws -> Data {
        let json = [VoIPCallConstants.callIDKey: callID.callID] as [AnyHashable: Any]
        
        do {
            return try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        }
        catch {
            throw VoIPCallHangupMessageError.generateJson(error: error)
        }
    }
}
