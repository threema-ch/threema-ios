import Foundation

/// State of a one 1:1 call, taken from its call messages only, and the state derived from them
///
/// Infos can arrive in any order and the first value of each wins. A terminal message or an expired timeout closes
/// the record, after which it ignores everything.
public struct CallRecord: Equatable, Sendable {

    // MARK: - Types

    /// Who placed the call
    enum Initiator: Int16, Sendable {
        case unknown = 0
        case me = 1
        case peer = 2
    }

    /// How the call ended
    enum Outcome: Int16, Sendable {
        case ended = 1
        case missed = 2
        case rejected = 3
        case rejectedTimeout = 4
        case rejectedUnknown = 5
    }

    /// State of the call as far as messages show
    enum State: Equatable, Sendable {
        case unknown
        case offered
        case ringing
        case answered
        case ended(Outcome)
    }

    /// Where a message was observed
    public enum Origin: Equatable, Sendable {
        case sentHere
        case reflectedOutgoing
        case received

        public init(inbound message: any VoIPCallMessageProtocol) {
            self = message.isOutgoing ? .reflectedOutgoing : .received
        }
    }

    /// The part of a call message that matters for the record. ICE candidates carry no facts and have no event
    enum Event: Equatable, Sendable {
        case offer
        case ringing
        case accept
        case reject(reason: VoIPCallAnswerMessage.MessageRejectReason)
        case hangup

        init?(_ message: any VoIPCallMessageProtocol) {
            switch message {
            case is VoIPCallOfferMessage:
                self = .offer
                
            case let answer as VoIPCallAnswerMessage:
                switch answer.action {
                case .call:
                    self = .accept
                case .reject:
                    self = .reject(reason: answer.rejectReason ?? .unknown)
                }
                
            case is VoIPCallRingingMessage:
                self = .ringing
                
            case is VoIPCallHangupMessage:
                self = .hangup
                
            default:
                return nil
            }
        }
    }

    /// Result of closing a record, everything needed to write its system message
    struct Closure: Equatable, Sendable {
        let outcome: Outcome
        let duration: TimeInterval?
        let date: Date
    }

    /// What applying an event did to the record
    enum Change: Equatable, Sendable {
        case unchanged
        case ignoredClosed
        case updated
        case closed(Closure)
    }

    // MARK: - Constants

    /// Extra time after a timeout before an unanswered call is expired, so that the hangup sent at the timeout
    /// normally closes the call first
    static let expiryGrace: TimeInterval = 30

    // MARK: - Public properties

    /// When this device first saw any message of the call
    private(set) var firstSeenAt: Date?
    private(set) var initiator: Initiator
    /// First ringing seen, from any device
    private(set) var ringingAt: Date?
    private(set) var answeredAt: Date?
    private(set) var outcome: Outcome?

    var isClosed: Bool {
        outcome != nil
    }

    var state: State {
        if let outcome {
            .ended(outcome)
        }
        else if answeredAt != nil {
            .answered
        }
        else if ringingAt != nil {
            .ringing
        }
        else if initiator != .unknown {
            .offered
        }
        else {
            .unknown
        }
    }

    /// When this record expires, nil if it never does
    var expiresAt: Date? {
        timesOutAt?.addingTimeInterval(Self.expiryGrace)
    }

    /// When an unanswered call times out, by the timers of the device running it
    private var timesOutAt: Date? {
        guard !isClosed, answeredAt == nil, let firstSeenAt else {
            return nil
        }

        switch initiator {
        case .peer:
            return firstSeenAt.addingTimeInterval(CallTimeouts.incomingRinging)
            
        case .me:
            if let ringingAt {
                return ringingAt.addingTimeInterval(CallTimeouts.outgoingRinging)
            }
            return firstSeenAt.addingTimeInterval(CallTimeouts.outgoingOffer)
            
        case .unknown:
            return nil
        }
    }
    
    private var closingOutcome: Outcome {
        answeredAt != nil || initiator == .me ? .ended : .missed
    }
    
    // MARK: - Lifecycle
    
    init(
        firstSeenAt: Date? = nil,
        initiator: Initiator = .unknown,
        ringingAt: Date? = nil,
        answeredAt: Date? = nil,
        outcome: Outcome? = nil
    ) {
        self.firstSeenAt = firstSeenAt
        self.initiator = initiator
        self.ringingAt = ringingAt
        self.answeredAt = answeredAt
        self.outcome = outcome
    }

    // MARK: - Apply
    
    @discardableResult
    mutating func apply(_ event: Event, from origin: Origin, at date: Date) -> Change {
        guard !isClosed else {
            return .ignoredClosed
        }

        let before = self

        if firstSeenAt == nil {
            firstSeenAt = date
        }

        switch event {
        case .offer:
            if initiator == .unknown {
                initiator = origin == .received ? .peer : .me
            }

        case .ringing:
            if ringingAt == nil {
                ringingAt = date
            }

        case .accept:
            if answeredAt == nil {
                answeredAt = date
            }

        case let .reject(reason):
            return close(with: Self.outcome(for: reason), at: date)

        case .hangup:
            return close(with: closingOutcome, at: date)
        }

        return self == before ? .unchanged : .updated
    }

    /// Close the record if its timeout has expired, as missed (incoming) or ended without duration (outgoing)
    ///
    /// Only call this once all pending messages are received, or an answer still in the queue would be missed.
    @discardableResult
    mutating func expire(now: Date) -> Change {
        guard !isClosed else {
            return .ignoredClosed
        }
        
        guard let expiresAt, now >= expiresAt, let timesOutAt else {
            return .unchanged
        }

        let outcome: Outcome = initiator == .me ? .ended : .missed
        self.outcome = outcome
        return .closed(Closure(outcome: outcome, duration: nil, date: timesOutAt))
    }

    // MARK: - Private functions

    private static func outcome(for reason: VoIPCallAnswerMessage.MessageRejectReason) -> Outcome {
        switch reason {
        case .timeout:
            .rejectedTimeout
            
        case .unknown:
            .rejectedUnknown
            
        default:
            // `.reject` and the deprecated reasons
            .rejected
        }
    }

    private mutating func close(with outcome: Outcome, at date: Date) -> Change {
        self.outcome = outcome

        let duration: TimeInterval? =
            if outcome == .ended, let answeredAt {
                max(0, date.timeIntervalSince(answeredAt))
            }
            else {
                nil
            }

        return .closed(Closure(outcome: outcome, duration: duration, date: date))
    }
}
