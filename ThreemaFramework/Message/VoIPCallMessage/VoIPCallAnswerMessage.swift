import Foundation
import WebRTC

public final class VoIPCallAnswerMessage: NSObject {
    
    public enum MessageAction: Int, CustomStringConvertible {
        case reject
        case call
                
        public var description: String {
            switch self {
            case .reject:
                "reject"
            case .call:
                "accept"
            }
        }
    }
    
    public enum MessageRejectReason: Int, CustomStringConvertible, Sendable {
        case unknown = 0
       
        @available(*, deprecated, message: "No longer used with 1:1 calls MD support.")
        case busy = 1
       
        case timeout = 2
        case reject = 3
       
        @available(*, deprecated, message: "No longer used with 1:1 calls MD support.")
        case disabled = 4
       
        @available(*, deprecated, message: "No longer used with 1:1 calls MD support.")
        case offHours = 5
        
        public init(rawValue: Int) {
            switch rawValue {
            case 1, 3, 4, 5:
                // We also return `.reject` for the deprecated values.
                self = .reject
            case 2:
                self = .timeout
            default:
                self = .unknown
            }
        }
        
        public var description: String {
            switch self {
            case .unknown:
                "unknown"
            case .busy:
                "busy"
            case .timeout:
                "timeout"
            case .reject:
                "reject"
            case .disabled:
                "disabled"
            case .offHours:
                "offHours"
            }
        }
    }
    
    public let action: MessageAction
    public var contactIdentity: String!
    public var answer: RTCSessionDescription?
    public var completion: (() -> Void)?
    public let callID: VoIPCallID
    public var date: Date?
    public let rejectReason: MessageRejectReason?
    let features: [String: Any?]?
    public let isVideoAvailable: Bool
    public let isUserInteraction: Bool
    
    public let receivedAsReflected: Bool?
    public let isOutgoing: Bool

    public init(
        action: MessageAction,
        answer: RTCSessionDescription?,
        rejectReason: MessageRejectReason?,
        features: [String: Any?]?,
        isVideoAvailable: Bool,
        isUserInteraction: Bool,
        callID: VoIPCallID,
        receivedAsReflected: Bool? = nil,
        isOutgoing: Bool,
        completion: (() -> Void)?
    ) {
        self.action = action
        self.answer = answer
        self.rejectReason = rejectReason
        self.completion = completion
        self.features = features
        self.isVideoAvailable = isVideoAvailable
        self.isUserInteraction = isUserInteraction
        self.callID = callID
        self.receivedAsReflected = receivedAsReflected
        self.isOutgoing = isOutgoing
       
        super.init()
    }
    
    public func description() -> String {
        switch action {
        case .reject:
            guard let rejectReason else {
                return "\(MessageAction.reject.description)/\(MessageRejectReason.unknown.description)"
            }
            return "\(MessageAction.reject.description)/\(rejectReason.description)"
            
        case .call:
            return MessageAction.call.description
        }
    }
}

// MARK: - VoIPCallMessageProtocol

extension VoIPCallAnswerMessage: VoIPCallMessageProtocol {
    static let kActionKey = "action"
    static let kAnswerKey = "answer"
    static let kRejectReasonKey = "rejectReason"
    static let kRTCSessionDescriptionTypeKey = "sdpType"
    static let kRTCSessionDescriptionSdpKey = "sdp"
    static let kFeaturesKey = "features"
    static let kFeaturesVideoKey = "video"
    
    enum VoIPCallAnswerMessageError: Error {
        case generateJson(error: Error)
    }

    public static func decodeAsObject<T>(
        _ dictionary: [AnyHashable: Any],
        receivedAsReflected: Bool,
        isOutgoing: Bool
    ) -> T where T: VoIPCallMessageProtocol {
        let tmpAction: MessageAction = VoIPCallAnswerMessage
            .MessageAction(rawValue: dictionary[VoIPCallAnswerMessage.kActionKey] as! Int)!
        
        var tmpRejectReason: VoIPCallAnswerMessage.MessageRejectReason?
        if let rejectReasonValue = dictionary[VoIPCallAnswerMessage.kRejectReasonKey] as? Int {
            tmpRejectReason = VoIPCallAnswerMessage.MessageRejectReason(rawValue: rejectReasonValue)
        }
        
        var tmpAnswer: RTCSessionDescription?
        if let answerKey = dictionary[VoIPCallAnswerMessage.kAnswerKey] {
            tmpAnswer = RTCSessionDescription.description(from: answerKey as! [AnyHashable: Any])
        }
        
        var tmpFeatures: [String: Any?]?
        var isVideoAvailable = false
        if let features = dictionary[kFeaturesKey] as? [String: Any?] {
            tmpFeatures = features
            
            if features.keys.contains(kFeaturesVideoKey) {
                isVideoAvailable = true
            }
        }
        
        let callID = VoIPCallID(callID: dictionary[VoIPCallConstants.callIDKey] as! UInt32)
        
        return VoIPCallAnswerMessage(
            action: tmpAction,
            answer: tmpAnswer,
            rejectReason: tmpRejectReason,
            features: tmpFeatures,
            isVideoAvailable: isVideoAvailable,
            isUserInteraction: false,
            callID: callID,
            receivedAsReflected: receivedAsReflected,
            isOutgoing: isOutgoing,
            completion: nil
        ) as! T
    }
    
    private func stringForType() -> String {
        if answer != nil {
            switch answer!.type {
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
        if answer != nil {
            json = [
                VoIPCallConstants.callIDKey: callID.callID,
                VoIPCallAnswerMessage.kActionKey: action.rawValue,
                VoIPCallAnswerMessage
                    .kAnswerKey: [
                        VoIPCallAnswerMessage.kRTCSessionDescriptionTypeKey: stringForType(),
                        VoIPCallAnswerMessage.kRTCSessionDescriptionSdpKey: answer?.sdp,
                    ],
                VoIPCallAnswerMessage.kRejectReasonKey: rejectReason ?? 0,
            ]
            if isVideoAvailable {
                json[VoIPCallAnswerMessage.kFeaturesKey] = [VoIPCallAnswerMessage.kFeaturesVideoKey: nil]
            }
        }
        else {
            json = [
                VoIPCallConstants.callIDKey: callID.callID,
                VoIPCallAnswerMessage.kActionKey: action.rawValue,
                VoIPCallAnswerMessage.kRejectReasonKey: rejectReason?.rawValue ?? 0,
            ]
        }
        
        do {
            return try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        }
        catch {
            throw VoIPCallAnswerMessageError.generateJson(error: error)
        }
    }
}
