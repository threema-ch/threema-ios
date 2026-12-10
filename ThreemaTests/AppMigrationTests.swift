import FileUtility
import Keychain
import KeychainTestHelper
import RemoteSecretProtocolTestHelper
import ThreemaEssentials

import XCTest
@testable import Threema
@testable import ThreemaFramework

final class AppMigrationTests: XCTestCase {
    private var testDatabase: TestDatabase!
    private var dbPreparer: TestDatabasePreparer!

    private var ddLoggerMock: DDLoggerMock!

    private var myIdentityStoreMock: MyIdentityStoreMock!
    private var groupManagerMock: GroupManagerMock!
    private var userSettingsMock: UserSettingsMock!

    private var pushEncryptionKey: Data!

    override func setUp() {
        AppGroup.setGroupID("group.ch.threema") // THREEMA_GROUP_IDENTIFIER @"group.ch.threema"

        testDatabase = TestDatabase()
        dbPreparer = testDatabase.preparer

        ddLoggerMock = DDLoggerMock()
        DDTTYLogger.sharedInstance?.logFormatter = LogFormatterCustom()
        DDLog.add(ddLoggerMock)

        myIdentityStoreMock = MyIdentityStoreMock()
        groupManagerMock = GroupManagerMock()
        userSettingsMock = UserSettingsMock()

        FileUtility.updateSharedInstance(with: FileUtility())
        
        // Workaround to ensure remote secret is initialized
        let remoteSecretManagerMock = RemoteSecretManagerMock()
        AppLaunchManager.shared.setRemoteSecretManager(remoteSecretManagerMock)
    }

    override func tearDown() {
        DDLog.remove(ddLoggerMock)
    }

    func testRunMigrationToLatestVersion() throws {
        setupDataForMigrationVersion4_8()
        setupDataForMigrationVersion5_5()
        setupDataForMigrationVersion5_6()
        setupDataForMigrationVersion5_7()
        setupDataForMigrationVersion5_9()
        setupDataForMigrationVersion5_9_2()
        setupDataForMigrationVersion6_0()
        setupDataForMigrationVersion6_2()
        setupDataForMigrationVersion6_2_1()
        try setupDataForMigrationVersion6_6()
        setupDataForMigrationVersion6_8_8()
        setupDataForMigrationVersion6_9()
        setupDataForMigrationVersion7_0_4()
        setupDataForMigrationVersion7_1()
        try setupDataForMigrationVersion7_4()
        setupDataForMigrationVersion7_5()
        setupDataForMigrationVersion7_6()

        // Verify that the migration was started by `doMigrate` and not some other function accidentally accessing the
        // database before the proper migration was initialized.
        try DatabaseManager(
            appGroupID: AppGroup.groupID(),
            remoteSecretManager: RemoteSecretProvider.remoteSecretManager
        ).migrateDB()

        // Setup mocks
        userSettingsMock.appMigratedToVersion = AppMigrationVersion.none.rawValue

        let keychainManagerMock = KeychainManagerMock()
        let businessInjectorMock = BusinessInjectorMock(
            entityManager: testDatabase.entityManager,
            groupManager: groupManagerMock,
            myIdentityStore: myIdentityStoreMock,
            userSettings: userSettingsMock,
            keychainManager: keychainManagerMock
        )

        let appMigration = AppMigration(
            businessInjector: businessInjectorMock
        )
        let expectedStepCount = AppMigration.pendingStepCount(userSettings: userSettingsMock)
        var finishedStepCount = 0

        try appMigration.run {
            finishedStepCount += 1
        }
       
        DDLog.sharedInstance.flushLog()

        XCTAssertEqual(finishedStepCount, expectedStepCount)
        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), 0)

        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 4.8 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 4.8 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.1 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.1 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.2 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.2 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.3.1 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 5.3.1 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.4 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.4 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.5 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] Removed own contact from contact list"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.5 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.6 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.6 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.7 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.7 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.9 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.9 successfully finished"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 5.9.2 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 5.9.2 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 6.0 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 6.0 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 6.2 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 6.2 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] Files migration to version 6.2.1 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] Files migration to version 6.2.1 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] Files migration to version 6.3 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] Files migration to version 6.3 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 6.6 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 6.6 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 6.8.8 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 6.8.8 successfully finished")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 6.9 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 6.9 successfully finished")
        )
        
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.0.4 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 7.0.4 successfully finished")
        )
        
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.3 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] App migration to version 7.3 successfully finished")
        )
        
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.4 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.4 successfully finished"))
        
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.5 started"))
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.5 successfully finished"))

        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.6 started"))
        XCTAssertTrue(
            ddLoggerMock
                .exists(message: "[AppMigration] Succeeded to remove lastUpdate of 1:1 conversations without content")
        )
        XCTAssertTrue(ddLoggerMock.exists(message: "[AppMigration] App migration to version 7.6 successfully finished"))

        XCTAssertEqual(1, keychainManagerMock.migrateToVersion0Calls)

        let entityManager = testDatabase.entityManager
        let conversations: [ConversationEntity] = entityManager.entityFetcher
            .conversationEntities() ?? []
        XCTAssertEqual(conversations.count, 12)

        // Checks for 4.8 migration
        for conversation in ["SENDER01", "SENDER02"]
            .map({ entityManager.entityFetcher.conversationEntity(for: $0) }) {
            XCTAssertEqual(
                entityManager.entityFetcher.unreadMessages(for: conversation!)!.count, 1
            )
        }

        // Checks for 5.5 migration

        let ownContact = entityManager.entityFetcher.ownIdentityContactEntity(myIdentity: myIdentityStoreMock.identity)
        // Own contact should be removed from contact list
        XCTAssertNil(ownContact)

        for conversation in conversations.filter(\.isGroup) {
            let ownMember = conversation.unwrappedMembers.filter { $0.identity == myIdentityStoreMock.identity }
            // Own contact should be removed from group
            XCTAssertEqual(ownMember.count, 0)
        }

        // Checks for 5.6 migration
        let blockList = userSettingsMock.blacklist
        XCTAssertFalse(blockList!.contains(myIdentityStoreMock.identity))

        // Checks for 5.7 migration
        let pushSettings = userSettingsMock.pushSettings
        XCTAssertEqual(pushSettings.count, 4)

        let pushSettingManager = PushSettingManager(
            userSettings: userSettingsMock,
            groupManager: GroupManagerMock(),
            entityManager: testDatabase.entityManager,
            markupParser: MarkupParser(),
            taskManager: TaskManagerMock(),
            isWorkApp: false
        )
        var pushSetting1 = pushSettingManager.find(forContact: ThreemaIdentity("ECHOECHO"))
        XCTAssertEqual(pushSetting1.type, .offPeriod)
        XCTAssertFalse(pushSetting1.mentioned)
        XCTAssertFalse(pushSetting1.muted)
        XCTAssertNotNil(pushSetting1.periodOffTillDate)

        var pushSetting2 = pushSettingManager.find(forContact: ThreemaIdentity("TESTID01"))
        XCTAssertEqual(pushSetting2.type, .off)
        XCTAssertFalse(pushSetting2.mentioned)
        XCTAssertTrue(pushSetting2.muted)
        XCTAssertNil(pushSetting2.periodOffTillDate)

        let groupIdentity = GroupIdentity(
            id: Data(BytesUtility.toBytes(hexString: "d25fe35845c34ebd")!),
            creator: ThreemaIdentity(myIdentityStoreMock.identity)
        )
        var pushSetting3 = pushSettingManager.find(forGroup: groupIdentity)
        XCTAssertEqual(pushSetting3.type, .on)
        XCTAssertTrue(pushSetting3.mentioned)
        XCTAssertFalse(pushSetting3.muted)
        XCTAssertNil(pushSetting3.periodOffTillDate)

        var pushSetting4 = pushSettingManager.find(forContact: ThreemaIdentity("MEMBER01"))
        XCTAssertEqual(pushSetting4.type, .off)
        XCTAssertFalse(pushSetting4.mentioned)
        XCTAssertFalse(pushSetting4.muted)
        XCTAssertNil(pushSetting4.periodOffTillDate)

        // Checks for 5.9 migration
        let conversation = entityManager.entityFetcher.conversationEntity(for: "FILEID01")!
        let fileMessages = entityManager.entityFetcher.fileMessageEntities(for: conversation)
        XCTAssertNotNil(fileMessages)

        for fileMessage in fileMessages! {
            XCTAssertEqual(fileMessage.caption, "Caption as database field")
        }

        XCTAssertNil(AppGroup.userDefaults().array(forKey: "UnknownGroupAlertList"))

        // Checks for 5.9.2 migration
        XCTAssertNil(AppGroup.userDefaults().object(forKey: "PendingCreateID"))
        // .noSetup because my identity is not valid
        XCTAssertEqual(AppSetupState.notSetup, AppSetup.state)

        // Checks for 6.0 migration
        XCTAssertFalse(businessInjectorMock.userSettings.safeIntroShown)

        // Checks for 6.2 migration
        XCTAssertNil(AppGroup.userDefaults().object(forKey: "LastWorkUpdateRequest"))

        // Checks for 6.3 migration (6.2.1 downgrade of 6.3+ was running before
        // (see `setupDataForMigrationVersion6_2_1()`)
        let outgoingQueuePath = FileUtility.shared.appDataDirectory(appGroupID: AppGroup.groupID())?
            .appendingPathComponent(
                "outgoingQueue",
                isDirectory: false
            )
        XCTAssertFalse(FileUtility.shared.fileExists(at: outgoingQueuePath))
        let taskQueuePath = FileUtility.shared.appDataDirectory(
            appGroupID: AppGroup.groupID()
        )?.appendingPathComponent(
            "taskQueue",
            isDirectory: false
        )
        XCTAssertTrue(FileUtility.shared.fileExists(at: taskQueuePath))
        
        // Checks for 6.6 migration
        // Ack/Dec
        let reactionConversation = entityManager.entityFetcher.conversationEntity(for: "REACTION")!
        let reactionConversationMessages = try XCTUnwrap(
            entityManager.entityFetcher
                .textMessageEntities(for: reactionConversation)
        )
        
        XCTAssertEqual(reactionConversationMessages.count, 2)
        for message in reactionConversationMessages {
            XCTAssertNil(message.userackDate)
            
            if message.isOwnMessage {
                let reaction = try XCTUnwrap(message.reactions?.first)
                XCTAssertNotNil(reaction.creator)
                XCTAssertEqual(reaction.reaction, "👎")
            }
            else {
                let reaction = try XCTUnwrap(message.reactions?.first)
                XCTAssertNil(reaction.creator)
                XCTAssertEqual(reaction.reaction, "👍")
            }
        }
        
        // Group reactions
        let reactionContact = entityManager.entityFetcher.contactEntity(for: "REACTION")!
        let reactionGroup = entityManager.entityFetcher.conversationEntities(for: reactionContact)?
            .first
        let reactionGroupMessage = try XCTUnwrap(
            (
                entityManager.entityFetcher
                    .textMessageEntities(for: reactionGroup!)
            )?.first
        )
        
        XCTAssertEqual(reactionGroupMessage.groupDeliveryReceipts!.count, 0)
        
        let reactions = try XCTUnwrap(reactionGroupMessage.reactions)
        for reaction in reactions {
            if reaction.creator == nil {
                XCTAssertNil(reaction.creator)
                XCTAssertEqual(reaction.reaction, "👎")
            }
            else {
                XCTAssertNotNil(reaction.creator)
                XCTAssertEqual(reaction.reaction, "👍")
            }
        }

        // Check for 6.8 migration
        XCTAssertEqual(keychainManagerMock.migrateToDowngradeCalls, 0)
        
        // Check for 6.8.8 migration
        XCTAssertEqual(["ABCDEFGH", "BCDEFGHI", "CDEFGHIJ"], userSettingsMock.profilePictureContactList as! [String])
    
        // Checks for 6.9 migration
        XCTAssertEqual(1, keychainManagerMock.migrateToVersion1Calls)
        XCTAssertEqual(1, keychainManagerMock.storeLicenseCalls.count)
        XCTAssertEqual(1, keychainManagerMock.storeMultiDeviceIDCalls.count)
        
        // Checks for 7.0.4 migration
        let dict = try XCTUnwrap(
            AppGroup.userDefaults()
                .object(forKey: "threema_mdm_configuration") as? [String: String]
        )
        XCTAssertEqual(dict["test"], "test")

        // Checks for 7.1 migration

        // Key added with computed value
        XCTAssertEqual(userSettingsMock.interfaceStyle, UIUserInterfaceStyle.dark.rawValue)
        // Values in old keys are removed
        XCTAssertNil(AppGroup.userDefaults().value(forKey: "DarkTheme"))
        XCTAssertNil(AppGroup.userDefaults().value(forKey: "UseSystemTheme"))
        
        // Checks for 7.4 migration
        let documentInbox = try XCTUnwrap(FileUtility.shared.appDocumentsDirectory?.appending(path: "Inbox"))
        XCTAssertFalse(FileUtility.shared.fileExists(at: documentInbox))

        // Key is moved out of the user defaults into the Keychain
        XCTAssertNil(AppGroup.userDefaults().object(forKey: AppMigration.legacyPushEncryptionKeyUserDefaultsKey))
        XCTAssertEqual(pushEncryptionKey, try KeychainManager.loadPushNotificationEncryptionKey())

        // Checks for 7.6 migration
        // Existing reactions are marked as read, so they don't show up in the next reaction notification
        let reactorConversation = try XCTUnwrap(entityManager.entityFetcher.conversationEntity(for: "REACTOR1"))
        let reactedMessage = try XCTUnwrap(
            entityManager.entityFetcher.textMessageEntities(for: reactorConversation)?.first
        )
        let unreadReactions = try XCTUnwrap(
            entityManager.entityFetcher.unreadMessageReactionEntities(for: reactedMessage)
        )
        XCTAssertTrue(unreadReactions.isEmpty)

        // The batch updates bypass the context, thus reload the values from the store
        testDatabase.context.main.refreshAllObjects()

        // 1:1 conversations without content don't get a last update from the 5.4 migration
        XCTAssertNil(entityManager.entityFetcher.conversationEntity(for: "FSONLY01")?.lastUpdate)
        XCTAssertNil(entityManager.entityFetcher.conversationEntity(for: "APPINFO1")?.lastUpdate)
        // The last update of an earlier 5.4 migration run is removed
        XCTAssertNil(entityManager.entityFetcher.conversationEntity(for: "FSONLY02")?.lastUpdate)
        // 1:1 conversations with content keep the last update of the 5.4 migration
        XCTAssertEqual(
            entityManager.entityFetcher.conversationEntity(for: "CONTENT1")?.lastUpdate,
            Date(timeIntervalSince1970: 0)
        )
    }

    // MARK: - Progress

    func testPendingStepCountIsZeroAtLatestVersion() {
        userSettingsMock.appMigratedToVersion = AppMigrationVersion.latestVersion.rawValue

        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), 0)
    }

    func testPendingStepCountIsOneBeforeLatestVersion() throws {
        let versionBeforeLatest = try XCTUnwrap(AppMigrationVersion.allCases.dropLast().last)
        userSettingsMock.appMigratedToVersion = versionBeforeLatest.rawValue

        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), 1)
    }

    func testPendingStepCountIncludesFilesMigrationOnlyWhenPending() {
        userSettingsMock.appMigratedToVersion = AppMigrationVersion.v6_3.rawValue
        let countWithoutFilesMigration = AppMigration.pendingStepCount(userSettings: userSettingsMock)

        // 6.2.1 and 6.3 only have a files migration, which counts as one step
        userSettingsMock.appMigratedToVersion = AppMigrationVersion.v6_2_1.rawValue
        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), countWithoutFilesMigration + 1)

        userSettingsMock.appMigratedToVersion = AppMigrationVersion.v6_2.rawValue
        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), countWithoutFilesMigration + 1)
    }

    func testPendingStepCountCountsEveryStepFromScratch() {
        userSettingsMock.appMigratedToVersion = AppMigrationVersion.none.rawValue

        // Every version except 6.2.1 and 6.3 has a step, and these two together are the files migration step
        let expectedStepCount = AppMigrationVersion.allCases.count - 1 - 2 + 1
        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), expectedStepCount)
    }

    func testPendingStepCountAfterDowngradeCountsEveryStepWithoutResettingVersion() {
        userSettingsMock.appMigratedToVersion = AppMigrationVersion.none.rawValue
        let countFromScratch = AppMigration.pendingStepCount(userSettings: userSettingsMock)

        let downgradedVersion = AppMigrationVersion.latestVersion.rawValue + 1
        userSettingsMock.appMigratedToVersion = downgradedVersion

        XCTAssertEqual(AppMigration.pendingStepCount(userSettings: userSettingsMock), countFromScratch)
        XCTAssertEqual(userSettingsMock.appMigratedToVersion, downgradedVersion)
    }

    func testRunReportsEachPendingStep() throws {
        let versionBeforeLatest = try XCTUnwrap(AppMigrationVersion.allCases.dropLast().last)
        userSettingsMock.appMigratedToVersion = versionBeforeLatest.rawValue

        let businessInjectorMock = BusinessInjectorMock(
            entityManager: testDatabase.entityManager,
            groupManager: groupManagerMock,
            myIdentityStore: myIdentityStoreMock,
            userSettings: userSettingsMock,
            keychainManager: KeychainManagerMock()
        )
        let appMigration = AppMigration(businessInjector: businessInjectorMock)
        var finishedStepCount = 0

        try appMigration.run {
            finishedStepCount += 1
        }

        XCTAssertEqual(finishedStepCount, 1)
        XCTAssertEqual(userSettingsMock.appMigratedToVersion, AppMigrationVersion.latestVersion.rawValue)
    }

    // MARK: - Setup

    private func setupDataForMigrationVersion4_8() {
        let calendar = Calendar.current

        let addTextMessage: (ConversationEntity, String, Bool) -> Void = { conversation, text, read in
            let date = calendar.date(byAdding: .second, value: +1, to: Date())!
            self.dbPreparer.createTextMessage(
                conversation: conversation,
                text: text,
                date: date,
                delivered: true,
                id: BytesUtility.generateRandomBytes(length: ThreemaProtocol.messageIDLength)!,
                isOwn: false,
                read: read,
                sent: false,
                userack: false,
                sender: conversation.contact,
                remoteSentDate: date
            )
        }

        let senders = ["SENDER01", "SENDER02"]
        for sender in senders {
            dbPreparer.save {
                let contact = dbPreparer.createContact(
                    publicKey: BytesUtility.generateRandomBytes(length: 32)!,
                    identity: sender
                )
                dbPreparer
                    .createConversation(typing: false, unreadMessageCount: 1, visibility: .default) { conversation in
                        conversation.contact = contact

                        addTextMessage(conversation, "text from \(sender)", false)
                        addTextMessage(conversation, "text from \(sender)", true)
                        addTextMessage(conversation, "text from \(sender)", false)
                    }
            }
        }
    }

    private func setupDataForMigrationVersion5_5() {
        dbPreparer.save {
            let ownContactIdentity = dbPreparer.createContact(
                publicKey: myIdentityStoreMock.publicKey,
                identity: myIdentityStoreMock.identity
            )

            let groupIdentity = GroupIdentity(id: BytesUtility.generateGroupID(), creator: ThreemaIdentity("MEMBER01"))
            let expectedMember01 = "MEMBER01"
            let expectedMember02 = "MEMBER02"

            let (groupEntity, conversation) = dbPreparer.save {

                let groupEntity = dbPreparer.createGroupEntity(
                    groupID: groupIdentity.id,
                    groupCreator: nil
                )

                let member01 = dbPreparer.createContact(
                    publicKey: BytesUtility.generatePublicKey(),
                    identity: expectedMember01
                )
                let member02 = dbPreparer.createContact(
                    publicKey: BytesUtility.generatePublicKey(),
                    identity: expectedMember02
                )

                let conversation = dbPreparer
                    .createConversation(typing: false, unreadMessageCount: 0, visibility: .default) { conversation in
                        conversation.groupID = groupEntity.groupID
                        conversation.groupMyIdentity = self.myIdentityStoreMock.identity
                        conversation.members?.insert(member01)
                        conversation.members?.insert(member02)
                        conversation.members?.insert(ownContactIdentity)
                        conversation.lastUpdate = Date(timeIntervalSince1970: 0)
                    }

                dbPreparer.createTextMessage(
                    conversation: conversation,
                    isOwn: false,
                    sender: member01,
                    remoteSentDate: Date()
                )

                return (groupEntity, conversation)
            }

            groupManagerMock.getGroupReturns.append(Group(
                myIdentityStore: myIdentityStoreMock,
                userSettings: userSettingsMock,
                pushSettingManager: PushSettingManagerMock(),
                groupEntity: groupEntity,
                conversation: conversation,
                lastSyncRequest: nil
            ))
        }
    }

    private func setupDataForMigrationVersion5_6() {
        // Setup mocks

        let mutableBlocklist = NSMutableOrderedSet()
        mutableBlocklist.add(myIdentityStoreMock.identity)
        userSettingsMock.blacklist = mutableBlocklist

        XCTAssertTrue(userSettingsMock.blacklist!.contains(myIdentityStoreMock.identity))
    }

    private func setupDataForMigrationVersion5_7() {
        dbPreparer.save {
            dbPreparer.createContact(identity: "ECHOECHO")
            dbPreparer.createContact(identity: "TESTID01")

            let groupID = Data(BytesUtility.toBytes(hexString: "d25fe35845c34ebd")!)
            let groupEntity = dbPreparer.createGroupEntity(
                groupID: groupID,
                groupCreator: nil
            )
            let conversation = dbPreparer.createConversation(groupID: groupID) { conversation in
                conversation.groupMyIdentity = self.myIdentityStoreMock.identity
            }

            groupManagerMock.getGroupReturns.append(Group(
                myIdentityStore: myIdentityStoreMock,
                userSettings: userSettingsMock,
                pushSettingManager: PushSettingManagerMock(),
                groupEntity: groupEntity,
                conversation: conversation,
                lastSyncRequest: nil
            ))
        }

        // Test data for `UserSetting.NoPushIdentities`
        AppGroup.userDefaults().setValue(["ECHOECHO", "MEMBER01", "D25FE35845C34EBD"], forKey: "NoPushIdentities")

        // Test data for `UserSetting.PushSettingsList`
        let dicKeyIdentity = NSString(string: "identity")
        let dicKeyType = NSString(string: "type")
        let dicKeyPeriodOffTillDate = NSString(string: "periodOffTillDate")
        let dicKeySilent = NSString(string: "silent")
        let dicKeyMentions = NSString(string: "mentions")

        let dateFormatter = Foundation.DateFormatter()
        dateFormatter.locale = Locale(identifier: "de_CH_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"

        let mutablePushSettingsList = NSMutableOrderedSet()

        // Group not exists in DB
        let dic1 = NSMutableDictionary()
        dic1.setObject("3fb9ad4261d0d30c", forKey: dicKeyIdentity)
        dic1.setObject(NSNumber(integerLiteral: 0), forKey: dicKeyMentions)
        dic1.setObject(NSNumber(integerLiteral: 0), forKey: dicKeySilent)
        dic1.setObject(NSNumber(integerLiteral: 0), forKey: dicKeyType)
        mutablePushSettingsList.add(dic1)

        let dic2 = NSMutableDictionary()
        dic2.setObject("ECHOECHO", forKey: dicKeyIdentity)
        dic2.setObject(NSNumber(integerLiteral: 0), forKey: dicKeyMentions)
        dic2.setObject(
            // Date in the future, type should be .offPeriod
            NSDate(timeIntervalSince1970: Date().addingTimeInterval(60).timeIntervalSince1970),
            forKey: dicKeyPeriodOffTillDate
        )
        dic2.setObject(NSNumber(integerLiteral: 0), forKey: dicKeySilent)
        dic2.setObject(NSNumber(integerLiteral: 2), forKey: dicKeyType)
        mutablePushSettingsList.add(dic2)

        let dic3 = NSMutableDictionary()
        dic3.setObject("TESTID01", forKey: dicKeyIdentity)
        dic3.setObject(NSNumber(integerLiteral: 0), forKey: dicKeyMentions)
        dic3.setObject(NSNumber(integerLiteral: 1), forKey: dicKeySilent)
        dic3.setObject(NSNumber(integerLiteral: 1), forKey: dicKeyType)
        mutablePushSettingsList.add(dic3)

        let dic4 = NSMutableDictionary()
        dic4.setObject("d25fe35845c34ebd", forKey: dicKeyIdentity)
        dic4.setObject(NSNumber(integerLiteral: 1), forKey: dicKeyMentions)
        dic4.setObject(
            // Date in the past, type should be .on
            NSDate(timeIntervalSince1970: dateFormatter.date(from: "2023-11-07T11:21:15+0000")!.timeIntervalSince1970),
            forKey: dicKeyPeriodOffTillDate
        )
        dic4.setObject(NSNumber(integerLiteral: 0), forKey: dicKeySilent)
        dic4.setObject(NSNumber(integerLiteral: 2), forKey: dicKeyType)
        mutablePushSettingsList.add(dic4)

        AppGroup.userDefaults().setValue(mutablePushSettingsList.array, forKey: "PushSettingsList")
    }

    private func setupDataForMigrationVersion5_9() {
        // Caption migration

        // Setup mocks
        let calendar = Calendar.current

        let addFileMessage: (ConversationEntity, String) -> Void = { conversation, caption in
            let testBundle = Bundle(for: AppMigrationTests.self)
            let testImageURL = testBundle.url(forResource: "Bild-1-0", withExtension: "jpg")
            let testImageData = try? Data(contentsOf: testImageURL!)
            let dbFile: FileDataEntity = self.dbPreparer.createFileDataEntity(data: testImageData!)

            let testThumbnailData = MediaConverter.getThumbnailFor(UIImage(data: testImageData!)!)?
                .jpegData(compressionQuality: 1.0)
            let testThumbnailFile: ImageDataEntity = self.dbPreparer.createImageDataEntity(
                data: testThumbnailData!,
                height: 100,
                width: 100
            )

            let date = calendar.date(byAdding: .second, value: +1, to: Date())!
            let encryptionKey = BytesUtility.generateRandomBytes(length: Int(kBlobKeyLen))!
            let messageID = BytesUtility.generateRandomBytes(length: ThreemaProtocol.messageIDLength)!

            let fileMessageEntity = self.dbPreparer.createFileMessageEntity(
                conversation: conversation,
                encryptionKey: encryptionKey,
                data: dbFile,
                thumbnail: testThumbnailFile,
                mimeType: "image/jpeg",
                type: NSNumber(integerLiteral: 1),
                messageID: messageID,
                date: date,
                isOwn: true,
                sent: true,
                delivered: true,
                read: true,
                userack: false
            )

            if let jsonWithoutCaption = FileMessageEncoder.jsonString(for: fileMessageEntity),
               let dataWithoutCaption = jsonWithoutCaption.data(using: .utf8),
               var dict = try? JSONSerialization.jsonObject(with: dataWithoutCaption) as? [String: AnyObject] {
                dict["d"] = caption as AnyObject
                let dataWithCaption = try? JSONSerialization.data(withJSONObject: dict)
                fileMessageEntity.json = String(data: dataWithCaption!, encoding: .utf8)
            }
        }

        dbPreparer.save {
            let contact = dbPreparer.createContact(
                publicKey: BytesUtility.generateRandomBytes(length: 32)!,
                identity: "FILEID01"
            )
            dbPreparer
                .createConversation(typing: false, unreadMessageCount: 0, visibility: .default) { conversation in
                    conversation.contact = contact
                    addFileMessage(conversation, "Caption as database field")
                    addFileMessage(conversation, "Caption as database field")
                    addFileMessage(conversation, "Caption as database field")
                }
        }

        // Unknown group message removal
        AppGroup.userDefaults()
            .setValue(
                ["groupid": BytesUtility.generateGroupID(), "creator": "CREATOR1"],
                forKey: "UnknownGroupAlertList"
            )
    }

    private func setupDataForMigrationVersion5_9_2() {
        // Setup should be completed
        AppGroup.userDefaults().set(false, forKey: "PendingCreateID")
    }

    private func setupDataForMigrationVersion6_0() {
        // SafeData with serialized key
        let safeDataStringWithKey =
            "YnBsaXN0MDDUAQIDBAUGBwpYJHZlcnNpb25ZJGFyY2hpdmVyVCR0b3BYJG9iamVjdHMSAAGGoF8QD05TS2V5ZWRBcmNoaXZlctEICVRyb290gAGvECMLDCdLTE1OT1BRUlNUVVZXWFlaW1xdXl9gYWJjZGVmZ2hpb1UkbnVsbN0NDg8QERITFBUWFxgZGhoaGhoaGiEiGhoaGl5tYXhCYWNrdXBCeXRlc11yZXRlbnRpb25EYXlzVnNlcnZlcl8QD2JhY2t1cFN0YXJ0ZWRBdFpiYWNrdXBTaXplXxAVbGFzdEFsZXJ0QmFja3VwRmFpbGVkWmxhc3RCYWNrdXBTa2V5ViRjbGFzc1xsYXN0Q2hlY2tzdW1baXNUcmlnZ2VyZWRcY3VzdG9tU2VydmVyWmxhc3RSZXN1bHSAAIAAgACAAIAAgACAAIACgCKAAIAAgACAANIoFSlKWk5TLm9iamVjdHOvECAqKywtLi8wMTIzNDU2Nzg5Ojs8PT4/K0FCQ0RFRkdHSYADgASABYAGgAeACIAJgAqAC4AMgA2ADoAPgBCAEYASgBOAFIAVgBaAF4AYgASAGYAagBuAHIAdgB6AH4AfgCCAIRATEOYQoBBsEPgQOBDTEH4QQRCmEFgQ2RBoECYQQxCMEM0QPRBLEGIQUxCrEPMQxhB4EGYQRBBbEOcQltJqa2xtWiRjbGFzc25hbWVYJGNsYXNzZXNXTlNBcnJheaJsblhOU09iamVjdNJqa3BxXxAZVGhyZWVtYUZyYW1ld29yay5TYWZlRGF0YaJybl8QGVRocmVlbWFGcmFtZXdvcmsuU2FmZURhdGEACAARABoAJAApADIANwBJAEwAUQBTAHkAfwCaAKkAtwC+ANAA2wDzAP4BAgEJARYBIgEvAToBPAE+AUABQgFEAUYBSAFKAUwBTgFQAVIBVAFZAWQBhwGJAYsBjQGPAZEBkwGVAZcBmQGbAZ0BnwGhAaMBpQGnAakBqwGtAa8BsQGzAbUBtwG5AbsBvQG/AcEBwwHFAccByQHLAc0BzwHRAdMB1QHXAdkB2wHdAd8B4QHjAeUB5wHpAesB7QHvAfEB8wH1AfcB+QH7Af0B/wIBAgMCBQIKAhUCHgImAikCMgI3AlMCVgAAAAAAAAIBAAAAAAAAAHMAAAAAAAAAAAAAAAAAAAJy"

        userSettingsMock.safeConfig = Data(base64Encoded: safeDataStringWithKey)
        userSettingsMock.safeIntroShown = true
    }

    private func setupDataForMigrationVersion6_2() {
        AppGroup.userDefaults().set(["Key", "Value"], forKey: "LastWorkUpdateRequest")
        AppGroup.userDefaults().synchronize()
    }

    private func setupDataForMigrationVersion6_2_1() {
        let outgoingQueuePath = FileUtility.shared.appDataDirectory(appGroupID: AppGroup.groupID())?
            .appendingPathComponent(
                "outgoingQueue",
                isDirectory: false
            )
        if FileUtility.shared.fileExists(at: outgoingQueuePath) {
            FileUtility.shared.deleteIfExists(at: outgoingQueuePath)
        }

        let taskQueuePath = FileUtility.shared.appDataDirectory(
            appGroupID: AppGroup.groupID()
        )?.appendingPathComponent(
            "taskQueue",
            isDirectory: false
        )
        if !FileUtility.shared.fileExists(at: taskQueuePath) {
            FileUtility.shared.write(contents: Data("Test".utf8), to: taskQueuePath)
        }
    }
    
    private func setupDataForMigrationVersion6_6() throws {
        let contact = dbPreparer.save {
            dbPreparer.createContact(
                publicKey: BytesUtility.generatePublicKey(),
                identity: "REACTION"
            )
        }

        try dbPreparer.save {
            // Ack/Dec
            let conversation = dbPreparer
                .createConversation(typing: false, unreadMessageCount: 0, visibility: .default) { conversation in
                    conversation.contact = contact
                }
            dbPreparer.createTextMessage(
                conversation: conversation,
                isOwn: false,
                userackDate: Date.now,
                userack: true,
                sender: contact,
                remoteSentDate: Date.now
            )
            dbPreparer.createTextMessage(
                conversation: conversation,
                isOwn: true,
                userackDate: Date.now,
                userack: false,
                sender: nil,
                remoteSentDate: nil
            )
            
            // Group reactions
            let groupID = BytesUtility.generateGroupID()
            let (_, _, groupConversation) = dbPreparer.createGroup(
                groupID: groupID,
                groupCreatorIdentity: "REACTION",
                members: ["REACTION"]
            )

            let groupTextMessage = dbPreparer.createTextMessage(
                conversation: groupConversation,
                isOwn: false,
                sender: contact,
                remoteSentDate: Date.now
            )

            groupTextMessage.groupDeliveryReceipts = [
                GroupDeliveryReceipt(
                    identity: "REACTION",
                    deliveryReceiptType: .acknowledged,
                    date: .now
                ),
                GroupDeliveryReceipt(
                    identity: myIdentityStoreMock.identity,
                    deliveryReceiptType: .declined,
                    date: .now
                ),
            ]
        }
    }
    
    private func setupDataForMigrationVersion6_8_8() {
        userSettingsMock.profilePictureContactList = ["Optional(\"ABCDEFGH\")", "Optional(\"BCDEFGHI\")", "CDEFGHIJ"]
    }

    private func setupDataForMigrationVersion6_9() {
        // Test data for Threema Work/OnPrem license
        AppGroup.userDefaults().setValue("user", forKey: "Threema license username")
        AppGroup.userDefaults().setValue("password", forKey: "Threema license password")
        AppGroup.userDefaults().setValue("http://threema.ch", forKey: "Threema OnPrem config URL")

        // Test data for Device ID of multi device
        AppGroup.userDefaults().setValue(BytesUtility.generateDeviceID(), forKey: "DeviceID")
    }

    private func setupDataForMigrationVersion7_0_4() {
        // Test data for Threema MDM migration
        let dict = ["test": "test"]
        UserDefaults.standard.set(dict, forKey: "threema_mdm_configuration")
    }
    
    func setupDataForMigrationVersion7_1() {
        // Test data for UIUserInterfaceStyle migration
        AppGroup.userDefaults().setValue(nil, forKey: kPreferenceInterfaceStyleKey)
        AppGroup.userDefaults().setValue(true, forKey: "DarkTheme")
        AppGroup.userDefaults().setValue(false, forKey: "UseSystemTheme")
    }
    
    func setupDataForMigrationVersion7_4() throws {
        // Create folder and files to be deleted
        
        let documentInbox = try XCTUnwrap(
            FileUtility.shared.appDocumentsDirectory?.appendingPathComponent("Inbox", isDirectory: true)
        )
        
        try FileUtility.shared.mkDir(at: documentInbox, withIntermediateDirectories: true, attributes: nil)
        
        let file1: URL = try XCTUnwrap(documentInbox.appending(path: "file1.txt"))
        FileUtility.shared.write(contents: Data("file1".utf8), to: file1)

        let test2: URL = try XCTUnwrap(FileUtility.shared.appDocumentsDirectory?.appending(path: "Inbox/test2"))
        FileUtility.shared.write(contents: Data("test2".utf8), to: test2)
    }
    
    func setupDataForMigrationVersion7_5() {
        pushEncryptionKey = BytesUtility.generateRandomBytes(length: 32)!
        AppGroup.userDefaults().set(pushEncryptionKey, forKey: AppMigration.legacyPushEncryptionKeyUserDefaultsKey)
    }

    func setupDataForMigrationVersion7_6() {
        dbPreparer.save {
            let contact = dbPreparer.createContact(
                publicKey: BytesUtility.generateRandomBytes(length: 32)!,
                identity: "REACTOR1"
            )
            let conversation = dbPreparer.createConversation(contactEntity: contact)
            let message = dbPreparer.createTextMessage(
                conversation: conversation,
                isOwn: true,
                sender: nil,
                remoteSentDate: nil
            )

            // Unread, as reactions were before the read state existed
            dbPreparer.createMessageReactionEntity(message: message, reaction: "🔮", contact: contact)

            // 1:1 conversations without last update, the 5.4 migration sets it to 1970

            // Only FS status messages, which are never set as last message
            let fsOnlyContact = dbPreparer.createContact(identity: "FSONLY01")
            let fsOnlyConversation = dbPreparer.createConversation(contactEntity: fsOnlyContact)
            dbPreparer.createSystemMessage(conversation: fsOnlyConversation, type: .fsSessionReset)

            // Only FS status messages and the last update of an earlier 5.4 migration run
            let migratedFSOnlyContact = dbPreparer.createContact(identity: "FSONLY02")
            let migratedFSOnlyConversation = dbPreparer.createConversation(contactEntity: migratedFSOnlyContact)
            migratedFSOnlyConversation.lastUpdate = Date(timeIntervalSince1970: 0)
            dbPreparer.createSystemMessage(conversation: migratedFSOnlyConversation, type: .fsSessionReset)

            // Only the other app info
            let appInfoContact = dbPreparer.createContact(identity: "APPINFO1")
            let appInfoConversation = dbPreparer.createConversation(contactEntity: appInfoContact)
            appInfoConversation.lastMessage = dbPreparer.createSystemMessage(
                conversation: appInfoConversation,
                type: .contactOtherAppInfo
            )

            // Content message
            let contentContact = dbPreparer.createContact(identity: "CONTENT1")
            let contentConversation = dbPreparer.createConversation(contactEntity: contentContact)
            contentConversation.lastMessage = dbPreparer.createTextMessage(
                conversation: contentConversation,
                isOwn: false,
                sender: contentContact,
                remoteSentDate: Date()
            )
        }
    }
}
