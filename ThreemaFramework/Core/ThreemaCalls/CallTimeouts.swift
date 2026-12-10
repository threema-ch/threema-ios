import Foundation

/// How long each side of a 1:1 call waits before giving up on an unanswered call
public enum CallTimeouts {
    /// How long an incoming call rings before the callee gives up
    public static let incomingRinging: TimeInterval = 60

    /// How long the caller waits from its offer for a ringing before hanging up
    public static let outgoingOffer: TimeInterval = 60

    /// How long the caller waits from the ringing for an answer before hanging up
    public static let outgoingRinging: TimeInterval = 50
}
