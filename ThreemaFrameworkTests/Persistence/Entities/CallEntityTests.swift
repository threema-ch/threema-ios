import RemoteSecretProtocolTestHelper
import XCTest
@testable import ThreemaFramework

final class CallEntityTests: XCTestCase {

    override func setUpWithError() throws {
        AppGroup.setGroupID("group.ch.threema") // THREEMA_GROUP_IDENTIFIER @"group.ch.threema"
    }

    // MARK: - Tests

    func testCreationFull() throws {
        try creationTestFull(encrypted: false)
    }

    func testCreationFullEncrypted() throws {
        try creationTestFull(encrypted: true)
    }

    func testCreationMinimal() throws {
        try creationTestMinimal(encrypted: false)
    }

    func testCreationMinimalEncrypted() throws {
        try creationTestMinimal(encrypted: true)
    }

    func testMissingEncryptedValuesReadAsDefault() throws {
        // Arrange: a row as it exists after the migration, i.e. without values for the new attributes
        let testDatabase = TestDatabase(encrypted: true)
        let entityManager = testDatabase.entityManager
        let contactEntity = testDatabase.preparer.save { testDatabase.preparer.createContact(identity: "TESTER01") }

        let callEntity = entityManager.performAndWaitSave {
            CallEntity(
                context: testDatabase.context.main,
                callID: 10,
                date: .now,
                initiator: 2,
                ringingAt: .now,
                answeredAt: .now,
                outcome: 1,
                contactEntity: contactEntity
            )
        }

        entityManager.performAndWaitSave {
            for key in ["initiatorEncrypted", "ringingAtEncrypted", "answeredAtEncrypted", "outcomeEncrypted"] {
                callEntity.setValue(nil, forKey: key)
            }
        }
        testDatabase.context.main.refresh(callEntity, mergeChanges: false)

        // Act
        let fetchedCallEntity = try XCTUnwrap(
            entityManager.entityFetcher.existingObject(with: callEntity.objectID) as? CallEntity
        )

        // Assert
        XCTAssertEqual(0, fetchedCallEntity.initiator)
        XCTAssertNil(fetchedCallEntity.ringingAt)
        XCTAssertNil(fetchedCallEntity.answeredAt)
        XCTAssertNil(fetchedCallEntity.outcome)
        XCTAssertEqual(CallRecord(firstSeenAt: fetchedCallEntity.date), fetchedCallEntity.callRecord)
    }

    func testCallRecordRoundTrip() throws {
        try callRecordRoundTrip(encrypted: false)
    }

    func testCallRecordRoundTripEncrypted() throws {
        try callRecordRoundTrip(encrypted: true)
    }

    func testOpenCallRecordRoundTrip() throws {
        // Arrange
        let testDatabase = TestDatabase()
        let entityManager = testDatabase.entityManager
        let contactEntity = testDatabase.preparer.save { testDatabase.preparer.createContact(identity: "TESTER01") }
        let record = CallRecord(firstSeenAt: Date(timeIntervalSince1970: 1_000_000), initiator: .peer)

        // Act
        let callEntity = entityManager.performAndWaitSave {
            let callEntity = CallEntity(context: testDatabase.context.main, callID: 10, contactEntity: contactEntity)
            callEntity.update(from: record)
            return callEntity
        }

        // Assert
        XCTAssertNil(callEntity.outcome)
        XCTAssertNil(callEntity.callRecord.outcome)
        XCTAssertEqual(record, callEntity.callRecord)
    }

    func testUpdateWritesOnlyChangedValues() throws {
        // Arrange
        let testDatabase = TestDatabase(encrypted: true)
        let entityManager = testDatabase.entityManager
        let contactEntity = testDatabase.preparer.save { testDatabase.preparer.createContact(identity: "TESTER01") }
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)

        let callEntity = entityManager.performAndWaitSave {
            let callEntity = CallEntity(context: testDatabase.context.main, callID: 10, contactEntity: contactEntity)
            callEntity.update(from: record)
            return callEntity
        }

        // Act & Assert: same facts again, nothing is encrypted
        testDatabase.remoteSecretCryptoMock.encryptCalls = 0
        entityManager.performAndWaitSave {
            callEntity.update(from: record)
        }
        XCTAssertEqual(0, testDatabase.remoteSecretCryptoMock.encryptCalls)

        // Act & Assert: one new fact, one value is encrypted
        record.apply(.ringing, from: .sentHere, at: t0.addingTimeInterval(1))
        entityManager.performAndWaitSave {
            callEntity.update(from: record)
        }
        XCTAssertEqual(1, testDatabase.remoteSecretCryptoMock.encryptCalls)
        XCTAssertEqual(record, callEntity.callRecord)
    }

    // MARK: - Private helpers

    private func creationTestFull(encrypted: Bool) throws {
        // Arrange
        let testDatabase = TestDatabase(encrypted: encrypted)
        let entityManager = testDatabase.entityManager

        let callID: NSNumber = 10
        let date = Date.now
        let initiator: Int16 = 2
        let ringingAt = date.addingTimeInterval(1)
        let answeredAt = date.addingTimeInterval(2)
        let outcome: Int16 = 1

        let contactEntity = testDatabase.preparer.save { testDatabase.preparer.createContact(identity: "TESTER01") }

        // Count only encrypt calls while saving `CallEntity`
        testDatabase.remoteSecretCryptoMock.encryptCalls = 0

        // Act
        let callEntity = entityManager.performAndWaitSave {
            CallEntity(
                context: testDatabase.context.main,
                callID: Int32(truncating: callID),
                date: date,
                initiator: initiator,
                ringingAt: ringingAt,
                answeredAt: answeredAt,
                outcome: outcome,
                contactEntity: contactEntity
            )
        }

        let fetchedCallEntity = try XCTUnwrap(
            entityManager.entityFetcher
                .existingObject(with: callEntity.objectID) as? CallEntity
        )

        // Assert
        XCTAssertEqual(callID, fetchedCallEntity.callID)
        XCTAssertEqual(date, fetchedCallEntity.date)
        XCTAssertEqual(initiator, fetchedCallEntity.initiator.int16Value)
        XCTAssertEqual(ringingAt, fetchedCallEntity.ringingAt)
        XCTAssertEqual(answeredAt, fetchedCallEntity.answeredAt)
        XCTAssertEqual(outcome, fetchedCallEntity.outcome?.int16Value)
        XCTAssertEqual(contactEntity.objectID, fetchedCallEntity.contact?.objectID)

        if encrypted {
            XCTAssertEqual(testDatabase.remoteSecretCryptoMock.decryptCalls, 0)
            XCTAssertEqual(testDatabase.remoteSecretCryptoMock.encryptCalls, 4)

            // Test faulting
            testDatabase.context.main.refresh(fetchedCallEntity, mergeChanges: false)

            XCTAssertEqual(initiator, fetchedCallEntity.initiator.int16Value)
            XCTAssertEqual(ringingAt.timeIntervalSince1970, fetchedCallEntity.ringingAt?.timeIntervalSince1970)
            XCTAssertEqual(answeredAt.timeIntervalSince1970, fetchedCallEntity.answeredAt?.timeIntervalSince1970)
            XCTAssertEqual(outcome, fetchedCallEntity.outcome?.int16Value)

            XCTAssertEqual(testDatabase.remoteSecretCryptoMock.decryptCalls, 4)
            XCTAssertEqual(testDatabase.remoteSecretCryptoMock.encryptCalls, 4)
        }
        else {
            XCTAssertEqual(testDatabase.remoteSecretCryptoMock.decryptCalls, 0)
            XCTAssertEqual(testDatabase.remoteSecretCryptoMock.encryptCalls, 0)
        }
    }

    private func creationTestMinimal(encrypted: Bool) throws {
        // Arrange
        let testDatabase = TestDatabase(encrypted: encrypted)
        let entityManager = testDatabase.entityManager
        let contactEntity = testDatabase.preparer.save { testDatabase.preparer.createContact(identity: "TESTER01") }

        // Act
        let callEntity = entityManager.performAndWaitSave {
            CallEntity(
                context: testDatabase.context.main,
                contactEntity: contactEntity
            )
        }

        let fetchedCallEntity = try XCTUnwrap(
            entityManager.entityFetcher
                .existingObject(with: callEntity.objectID) as? CallEntity
        )

        // Assert
        XCTAssertEqual(contactEntity.objectID, fetchedCallEntity.contact?.objectID)
        XCTAssertEqual(0, fetchedCallEntity.initiator)
        XCTAssertNil(fetchedCallEntity.ringingAt)
        XCTAssertNil(fetchedCallEntity.answeredAt)
        XCTAssertNil(fetchedCallEntity.outcome)
    }

    /// Round trip of a `CallRecord` with every fact set through `CallEntity`, faulted in between, which on the
    /// encrypted
    /// model also clears the decrypted caches
    private func callRecordRoundTrip(encrypted: Bool) throws {
        // Arrange
        let testDatabase = TestDatabase(encrypted: encrypted)
        let entityManager = testDatabase.entityManager
        let contactEntity = testDatabase.preparer.save { testDatabase.preparer.createContact(identity: "TESTER01") }
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        var record = CallRecord()
        record.apply(.offer, from: .received, at: t0)
        record.apply(.ringing, from: .sentHere, at: t0.addingTimeInterval(1))
        record.apply(.accept, from: .reflectedOutgoing, at: t0.addingTimeInterval(2))
        record.apply(.hangup, from: .received, at: t0.addingTimeInterval(32))

        // Act
        let callEntity = entityManager.performAndWaitSave {
            let callEntity = CallEntity(context: testDatabase.context.main, callID: 10, contactEntity: contactEntity)
            callEntity.update(from: record)
            return callEntity
        }

        testDatabase.context.main.refresh(callEntity, mergeChanges: false)

        let fetchedCallEntity = try XCTUnwrap(
            entityManager.entityFetcher
                .existingObject(with: callEntity.objectID) as? CallEntity
        )

        // Assert
        XCTAssertEqual(record, fetchedCallEntity.callRecord)
        XCTAssertEqual(t0, fetchedCallEntity.date)
    }
}
