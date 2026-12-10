import Foundation

public protocol VoIPCallMessageProtocol: VoIPCallIDProtocol {
    var completion: (() -> Void)? { get }

    /// When the sender created the message (`AbstractMessage.date`), the same on every device; nil for messages created
    /// here. Not encoded.
    var date: Date? { get }
    
    var receivedAsReflected: Bool? { get }
    var isOutgoing: Bool { get }

    static func decodeAsObject<T: VoIPCallMessageProtocol>(
        _ dictionary: [AnyHashable: Any],
        receivedAsReflected: Bool,
        isOutgoing: Bool
    ) -> T
    
    func encodeAsJson() throws -> Data
}
