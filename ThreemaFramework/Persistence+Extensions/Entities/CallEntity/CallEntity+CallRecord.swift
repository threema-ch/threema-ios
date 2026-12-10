import Foundation

extension CallEntity {

    /// Facts of this call. `date` holds `firstSeenAt`.
    var callRecord: CallRecord {
        CallRecord(
            firstSeenAt: date,
            initiator: CallRecord.Initiator(rawValue: initiator.int16Value) ?? .unknown,
            ringingAt: ringingAt,
            answeredAt: answeredAt,
            outcome: outcome.flatMap { CallRecord.Outcome(rawValue: $0.int16Value) }
        )
    }

    /// Store the facts of `record`. Only changed values are set: on the encrypted model every set is a real change.
    func update(from record: CallRecord) {
        if let firstSeenAt = record.firstSeenAt, date != firstSeenAt {
            date = firstSeenAt
        }

        let initiator = NSNumber(value: record.initiator.rawValue)
        if self.initiator != initiator {
            self.initiator = initiator
        }

        if ringingAt != record.ringingAt {
            ringingAt = record.ringingAt
        }

        if answeredAt != record.answeredAt {
            answeredAt = record.answeredAt
        }

        let outcome = record.outcome.map { NSNumber(value: $0.rawValue) }
        if self.outcome != outcome {
            self.outcome = outcome
        }
    }
}
