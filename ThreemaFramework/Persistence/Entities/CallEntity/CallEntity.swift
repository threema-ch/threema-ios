import CoreData
import Foundation
import ThreemaMacros

@objc(CallEntity)
public final class CallEntity: ThreemaManagedObject {
    
    // MARK: Attributes

    @NSManaged public var callID: NSNumber?
    @NSManaged public var date: Date?
   
    @EncryptedField
    @objc public dynamic var initiator: NSNumber {
        get {
            getInitiator()
        }

        set {
            setInitiator(newValue)
        }
    }

    @EncryptedField
    @objc public dynamic var ringingAt: Date? {
        get {
            getRingingAt()
        }

        set {
            setRingingAt(newValue)
        }
    }

    @EncryptedField
    @objc public dynamic var answeredAt: Date? {
        get {
            getAnsweredAt()
        }

        set {
            setAnsweredAt(newValue)
        }
    }

    @EncryptedField
    @objc public dynamic var outcome: NSNumber? {
        get {
            getOutcome()
        }

        set {
            setOutcome(newValue)
        }
    }

    // MARK: Relationships

    @NSManaged public var contact: ContactEntity?

    // MARK: Private properties

    // Cached decrypted values
    private var decryptedInitiator: Int16?
    private var decryptedRingingAt: Date?
    private var decryptedAnsweredAt: Date?
    private var decryptedOutcome: Int16?

    // MARK: - Lifecycle

    /// Preferred initializer that ensures all non optional values are set
    /// - Parameters:
    ///   - context: NSManagedObjectContext to insert created entity into
    ///   - callID: ID of the call
    ///   - date: Date the call was first seen by this device
    ///   - initiator: Raw value of `CallRecord.Initiator`
    ///   - ringingAt: Date the first ringing was seen
    ///   - answeredAt: Date the first accepting answer was seen
    ///   - outcome: Raw value of `CallRecord.Outcome`, nil while the call is open
    ///   - contactEntity: Contact the call was held with
    init(
        context: NSManagedObjectContext,
        callID: Int32? = nil,
        date: Date? = nil,
        initiator: Int16 = 0,
        ringingAt: Date? = nil,
        answeredAt: Date? = nil,
        outcome: Int16? = nil,
        contactEntity: ContactEntity?
    ) {
        let entity = NSEntityDescription.entity(forEntityName: "Call", in: context)!
        super.init(entity: entity, insertInto: context)
        
        if let callID {
            self.callID = callID as NSNumber
        }
        if let date {
            self.date = date
        }
        
        setInitiator(NSNumber(value: initiator))
        setRingingAt(ringingAt)
        setAnsweredAt(answeredAt)
        setOutcome(outcome.map { NSNumber(value: $0) })

        self.contact = contactEntity
    }
    
    @objc override private init(entity: NSEntityDescription, insertInto context: NSManagedObjectContext?) {
        super.init(entity: entity, insertInto: context)
    }
    
    @available(*, unavailable)
    init() {
        fatalError("\(#function) not implemented")
    }
    
    @available(*, unavailable)
    convenience init(context: NSManagedObjectContext) {
        fatalError("\(#function) not implemented")
    }

    // MARK: - Custom get/set functions

    // MARK: Initiator

    private func getInitiator() -> NSNumber {
        var value: NSNumber = 0 // Default value
        guard let managedObjectContext else {
            return value
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            decryptOptional(&decryptedInitiator, forKey: Self.encryptedInitiatorName)
            if let decryptedInitiator {
                value = NSNumber(value: decryptedInitiator)
            }
        }
        else {
            willAccessValue(forKey: Self.initiatorName)
            value = primitiveValue(forKey: Self.initiatorName) as? NSNumber ?? value
            didAccessValue(forKey: Self.initiatorName)
        }
        return value
    }

    private func setInitiator(_ newValue: NSNumber) {
        guard let managedObjectContext else {
            return
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            encryptOptional(newValue.int16Value, forKey: Self.encryptedInitiatorName)
            decryptedInitiator = newValue.int16Value
        }
        else {
            willChangeValue(forKey: Self.initiatorName)
            setPrimitiveValue(newValue, forKey: Self.initiatorName)
            didChangeValue(forKey: Self.initiatorName)
        }
    }

    // MARK: RingingAt

    private func getRingingAt() -> Date? {
        var value: Date?
        guard let managedObjectContext else {
            return value
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            decryptOptional(&decryptedRingingAt, forKey: Self.encryptedRingingAtName)
            value = decryptedRingingAt
        }
        else {
            willAccessValue(forKey: Self.ringingAtName)
            value = primitiveValue(forKey: Self.ringingAtName) as? Date
            didAccessValue(forKey: Self.ringingAtName)
        }
        return value
    }

    private func setRingingAt(_ newValue: Date?) {
        guard let managedObjectContext else {
            return
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            encryptOptional(newValue, forKey: Self.encryptedRingingAtName)
            decryptedRingingAt = newValue
        }
        else {
            willChangeValue(forKey: Self.ringingAtName)
            setPrimitiveValue(newValue, forKey: Self.ringingAtName)
            didChangeValue(forKey: Self.ringingAtName)
        }
    }

    // MARK: AnsweredAt

    private func getAnsweredAt() -> Date? {
        var value: Date?
        guard let managedObjectContext else {
            return value
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            decryptOptional(&decryptedAnsweredAt, forKey: Self.encryptedAnsweredAtName)
            value = decryptedAnsweredAt
        }
        else {
            willAccessValue(forKey: Self.answeredAtName)
            value = primitiveValue(forKey: Self.answeredAtName) as? Date
            didAccessValue(forKey: Self.answeredAtName)
        }
        return value
    }

    private func setAnsweredAt(_ newValue: Date?) {
        guard let managedObjectContext else {
            return
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            encryptOptional(newValue, forKey: Self.encryptedAnsweredAtName)
            decryptedAnsweredAt = newValue
        }
        else {
            willChangeValue(forKey: Self.answeredAtName)
            setPrimitiveValue(newValue, forKey: Self.answeredAtName)
            didChangeValue(forKey: Self.answeredAtName)
        }
    }

    // MARK: Outcome

    private func getOutcome() -> NSNumber? {
        var value: NSNumber?
        guard let managedObjectContext else {
            return value
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            decryptOptional(&decryptedOutcome, forKey: Self.encryptedOutcomeName)
            value = decryptedOutcome.map { NSNumber(value: $0) }
        }
        else {
            willAccessValue(forKey: Self.outcomeName)
            value = primitiveValue(forKey: Self.outcomeName) as? NSNumber
            didAccessValue(forKey: Self.outcomeName)
        }
        return value
    }

    private func setOutcome(_ newValue: NSNumber?) {
        guard let managedObjectContext else {
            return
        }

        if managedObjectContext.usesAdditionallyEncryptedModel {
            encryptOptional(newValue?.int16Value, forKey: Self.encryptedOutcomeName)
            decryptedOutcome = newValue?.int16Value
        }
        else {
            willChangeValue(forKey: Self.outcomeName)
            setPrimitiveValue(newValue, forKey: Self.outcomeName)
            didChangeValue(forKey: Self.outcomeName)
        }
    }

    // MARK: - Reset cached values

    override public func didChangeValue(forKey key: String) {
        if key == Self.encryptedInitiatorName {
            decryptedInitiator = nil
        }
        else if key == Self.encryptedRingingAtName {
            decryptedRingingAt = nil
        }
        else if key == Self.encryptedAnsweredAtName {
            decryptedAnsweredAt = nil
        }
        else if key == Self.encryptedOutcomeName {
            decryptedOutcome = nil
        }
        super.didChangeValue(forKey: key)
    }

    override public func didTurnIntoFault() {
        decryptedInitiator = nil
        decryptedRingingAt = nil
        decryptedAnsweredAt = nil
        decryptedOutcome = nil
        super.didTurnIntoFault()
    }
}
