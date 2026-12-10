import Foundation
import WebRTC

public final class VoIPCallIceCandidatesMessage: NSObject {
    public let removed: Bool
    public let candidates: [RTCIceCandidate]
    public var contactIdentity: String!
    public let callID: VoIPCallID
    public var date: Date?
    public var completion: (() -> Void)?
    
    public let receivedAsReflected: Bool?
    public let isOutgoing: Bool
    
    public init(
        removed: Bool,
        candidates: [RTCIceCandidate],
        callID: VoIPCallID,
        receivedAsReflected: Bool? = nil,
        isOutgoing: Bool,
        completion: (() -> Void)?
    ) {
        self.removed = removed
        self.candidates = candidates
        self.callID = callID
        self.receivedAsReflected = receivedAsReflected
        self.isOutgoing = isOutgoing
        self.completion = completion
        super.init()
    }
}

// MARK: - VoIPCallMessageProtocol

extension VoIPCallIceCandidatesMessage: VoIPCallMessageProtocol {
    
    enum VoIPCallIceCandidatesMessageError: Error {
        case generateJson(error: Error)
    }
    
    enum Keys: String {
        case removed
        case candidates
        case candidate
        case sdpMid
        case sdpMLineIndex
        case ufrag
    }
    
    public static func decodeAsObject<T>(_ dictionary: [AnyHashable: Any], receivedAsReflected: Bool, isOutgoing: Bool) -> T where T: VoIPCallMessageProtocol {
        let removed = dictionary[Keys.removed.rawValue] as! Bool
        let tmpCandidates = dictionary[Keys.candidates.rawValue] as? [[AnyHashable: Any]]
        var candidates = [RTCIceCandidate]()
        
        if tmpCandidates != nil {
            for (_, dict) in tmpCandidates!.enumerated() {
                let sdp = dict[Keys.candidate.rawValue] as! String
                let sdpMLineIndex = dict[Keys.sdpMLineIndex.rawValue] as! Int32
                let sdpMid = dict[Keys.sdpMid.rawValue] as! String
                let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
                candidates.append(candidate)
            }
        }
        
        let callID = VoIPCallID(callID: dictionary[VoIPCallConstants.callIDKey] as! UInt32)

        return VoIPCallIceCandidatesMessage(
            removed: removed,
            candidates: candidates,
            callID: callID,
            receivedAsReflected: receivedAsReflected,
            isOutgoing: isOutgoing,
            completion: nil
        ) as! T
    }
    
    public func encodeAsJson() throws -> Data {
        var candidates = [[AnyHashable: Any]]()
        for (_, candidate) in self.candidates.enumerated() {
            var dict = [AnyHashable: Any]()
            dict[Keys.candidate.rawValue] = candidate.sdp
            dict[Keys.sdpMid.rawValue] = candidate.sdpMid
            dict[Keys.sdpMLineIndex.rawValue] = candidate.sdpMLineIndex
            candidates.append(dict)
        }
        let json = [
            VoIPCallConstants.callIDKey: callID.callID,
            Keys.removed.rawValue: removed,
            Keys.candidates.rawValue: candidates,
        ] as [AnyHashable: Any]
        do {
            return try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        }
        catch {
            throw VoIPCallIceCandidatesMessageError.generateJson(error: error)
        }
    }
}
