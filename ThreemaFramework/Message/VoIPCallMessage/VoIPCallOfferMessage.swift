import Foundation
import WebRTC

public final class VoIPCallOfferMessage: NSObject {
    public var offer: RTCSessionDescription?
    public var contactIdentity: String!
    public var completion: (() -> Void)?
    public let callID: VoIPCallID
    public var date: Date?
    
    var features: [String: Any?]?
    public var isVideoAvailable: Bool
    
    public let receivedAsReflected: Bool?
    public let isOutgoing: Bool
    
    public init(
        offer: RTCSessionDescription?,
        features: [String: Any?]?,
        isVideoAvailable: Bool,
        callID: VoIPCallID,
        receivedAsReflected: Bool? = nil,
        isOutgoing: Bool,
        completion: (() -> Void)?
    ) {
        self.offer = offer
        self.completion = completion
        self.features = features
        self.isVideoAvailable = isVideoAvailable
        self.callID = callID
        self.receivedAsReflected = receivedAsReflected
        self.isOutgoing = isOutgoing
        
        super.init()
    }
}

// MARK: - VoIPCallMessageProtocol

extension VoIPCallOfferMessage: VoIPCallMessageProtocol {
    static let kOfferKey = "offer"
    static let kRTCSessionDescriptionTypeKey = "sdpType"
    static let kRTCSessionDescriptionSdpKey = "sdp"
    static let kFeaturesKey = "features"
    static let kFeaturesVideoKey = "video"
    static let kCallID = "callId"
    
    enum VoIPCallOfferMessageError: Error {
        case generateJson(error: Error)
    }

    public static func decodeAsObject<T>(
        _ dictionary: [AnyHashable: Any],
        receivedAsReflected: Bool,
        isOutgoing: Bool
    ) -> T where T: VoIPCallMessageProtocol {
        var tmpOffer: RTCSessionDescription?
        if let offerKey = dictionary[VoIPCallOfferMessage.kOfferKey] {
            tmpOffer = RTCSessionDescription.description(from: offerKey as! [AnyHashable: Any])
        }
        
        var tmpFeatures: [String: Any?]?
        var isVideoAvailable = false
        if let features = dictionary[kFeaturesKey] as? [String: Any?] {
            tmpFeatures = features
            if features.keys.contains(kFeaturesVideoKey) {
                isVideoAvailable = true
            }
        }
        let callID = VoIPCallID(callID: dictionary[kCallID] as? UInt32 ?? 0)
        return VoIPCallOfferMessage(
            offer: tmpOffer,
            features: tmpFeatures,
            isVideoAvailable: isVideoAvailable,
            callID: callID,
            receivedAsReflected: receivedAsReflected,
            isOutgoing: isOutgoing,
            completion: nil
        ) as! T
    }
    
    private func stringForType() -> String {
        if offer != nil {
            switch offer!.type {
            case .offer:
                return "offer"
            case .prAnswer:
                return "pranswer"
            case .answer:
                return "answer"
            default:
                return ""
            }
        }
        return ""
    }
        
    public func encodeAsJson() throws -> Data {
        var json = [AnyHashable: Any]()
        if offer != nil {
            json = [
                VoIPCallOfferMessage.kCallID: callID.callID,
                VoIPCallOfferMessage
                    .kOfferKey: [
                        VoIPCallOfferMessage.kRTCSessionDescriptionTypeKey: stringForType(),
                        VoIPCallOfferMessage.kRTCSessionDescriptionSdpKey: offer?.sdp,
                    ],
            ]
            if isVideoAvailable {
                json[VoIPCallOfferMessage.kFeaturesKey] = [VoIPCallOfferMessage.kFeaturesVideoKey: nil]
            }
        }
        
        do {
            return try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        }
        catch {
            throw VoIPCallOfferMessageError.generateJson(error: error)
        }
    }
}
