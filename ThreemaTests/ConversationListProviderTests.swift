import Combine
import CoreData
import Testing
import UIKit
@testable import Threema
@testable import ThreemaFramework

@Suite("Conversation List Provider Tests")
@MainActor
final class ConversationListProviderTests {

    private let db: TestDatabase
    private let userSettings: UserSettingsMock
    private var cancellables = Set<AnyCancellable>()

    init() {
        AppGroup.setGroupID("group.ch.threema") // THREEMA_GROUP_IDENTIFIER
        db = TestDatabase()
        userSettings = UserSettingsMock()
    }

    // MARK: - Last message

    @Test("A delivery state change of the last message reconfigures its conversation")
    func lastMessageDeliveryStateChangeReconfiguresConversation() throws {
        let (conversation, lastMessage) = makeConversation(identity: "ECHOECHO")
        let provider = makeProvider()
        let snapshots = record(provider)

        db.preparer.save {
            lastMessage.delivered = NSNumber(booleanLiteral: true)
        }

        let snapshot = try #require(snapshots.last)
        #expect(snapshot.reconfiguredItemIdentifiers == [conversation.objectID])
    }

    @Test("A deleted last message reconfigures its conversation")
    func deletedLastMessageReconfiguresConversation() throws {
        let (conversation, lastMessage) = makeConversation(identity: "ECHOECHO")
        let provider = makeProvider()
        let snapshots = record(provider)

        db.preparer.save {
            lastMessage.deletedAt = Date()
        }

        let snapshot = try #require(snapshots.last)
        #expect(snapshot.reconfiguredItemIdentifiers == [conversation.objectID])
    }

    @Test("An edited last message reconfigures its conversation")
    func editedLastMessageReconfiguresConversation() throws {
        let (conversation, lastMessage) = makeConversation(identity: "ECHOECHO")
        let provider = makeProvider()
        let snapshots = record(provider)

        db.preparer.save {
            lastMessage.text = "Edited"
        }

        let snapshot = try #require(snapshots.last)
        #expect(snapshot.reconfiguredItemIdentifiers == [conversation.objectID])
    }

    @Test("A change to an older message does not reconfigure its conversation")
    func olderMessageChangeDoesNotReconfigure() {
        let (conversation, _) = makeConversation(identity: "ECHOECHO")
        var olderMessage: TextMessageEntity!
        db.preparer.save {
            olderMessage = db.preparer.createTextMessage(
                conversation: conversation,
                text: "Older",
                date: Date().addingTimeInterval(-60),
                delivered: false,
                isOwn: true,
                sender: nil,
                remoteSentDate: nil
            )
        }
        let provider = makeProvider()
        let snapshots = record(provider)

        db.preparer.save {
            olderMessage.delivered = NSNumber(booleanLiteral: true)
        }

        #expect(snapshots.allSatisfy(\.reconfiguredItemIdentifiers.isEmpty))
    }

    // MARK: - Refresh of all rows

    @Test("A significant time change reconfigures all conversations, so dates move to the new day")
    func significantTimeChangeReconfiguresAll() throws {
        let first = makeConversation(identity: "ECHOECHO").conversation
        let second = makeConversation(identity: "MEMBER01").conversation
        let provider = makeProvider()
        let snapshots = record(provider)

        NotificationCenter.default.post(name: UIApplication.significantTimeChangeNotification, object: nil)

        let snapshot = try #require(snapshots.last)
        #expect(Set(snapshot.reconfiguredItemIdentifiers) == [first.objectID, second.objectID])
    }

    @Test(
        "Notifications that change names reconfigure all conversations",
        arguments: [kNotificationBlockedContact, kNotificationAddressbookSyncronized]
    )
    func nameChangingNotificationReconfiguresAll(name: String) throws {
        let first = makeConversation(identity: "ECHOECHO").conversation
        let second = makeConversation(identity: "MEMBER01").conversation
        let provider = makeProvider()
        let snapshots = record(provider)

        NotificationCenter.default.post(name: Notification.Name(name), object: nil)

        let snapshot = try #require(snapshots.last)
        #expect(Set(snapshot.reconfiguredItemIdentifiers) == [first.objectID, second.objectID])
    }

    @Test("Blocking a contact reconfigures all conversations, so the blocked name is shown")
    func blockListChangeReconfiguresAll() throws {
        let first = makeConversation(identity: "ECHOECHO").conversation
        let second = makeConversation(identity: "MEMBER01").conversation
        let provider = makeProvider()
        let snapshots = record(provider)

        let settings: any UserSettingsProtocol = userSettings
        settings.blacklist = NSOrderedSet(array: ["ECHOECHO"])

        let snapshot = try #require(snapshots.last)
        #expect(Set(snapshot.reconfiguredItemIdentifiers) == [first.objectID, second.objectID])
    }

    @Test("A reconfiguration does not repeat the reconfigured items of the previous one")
    func reconfigurationsDoNotAccumulate() throws {
        let (conversation, lastMessage) = makeConversation(identity: "ECHOECHO")
        let other = makeConversation(identity: "MEMBER01").conversation
        let provider = makeProvider()
        let snapshots = record(provider)

        NotificationCenter.default.post(name: UIApplication.significantTimeChangeNotification, object: nil)
        db.preparer.save {
            lastMessage.delivered = NSNumber(booleanLiteral: true)
        }

        let snapshot = try #require(snapshots.last)
        #expect(snapshot.reconfiguredItemIdentifiers == [conversation.objectID])
        #expect(!snapshot.reconfiguredItemIdentifiers.contains(other.objectID))
    }

    // MARK: - Helpers

    private func makeProvider() -> ConversationListProvider {
        ConversationListProvider(
            archived: false,
            hidePrivateChats: false,
            entityManager: db.entityManager,
            userSettings: userSettings
        )
    }

    /// Collects the snapshots the provider publishes from now on
    private func record(_ provider: ConversationListProvider) -> SnapshotRecorder {
        let recorder = SnapshotRecorder()
        provider.currentSnapshot
            .dropFirst()
            .sink { recorder.snapshots.append($0) }
            .store(in: &cancellables)
        return recorder
    }

    private func makeConversation(
        identity: String
    ) -> (conversation: ConversationEntity, lastMessage: TextMessageEntity) {
        var conversation: ConversationEntity!
        var lastMessage: TextMessageEntity!
        db.preparer.save {
            let contact = db.preparer.createContact(identity: identity)
            conversation = db.preparer.createConversation(contactEntity: contact)
            lastMessage = db.preparer.createTextMessage(
                conversation: conversation,
                text: "Hello World",
                delivered: false,
                isOwn: true,
                sender: nil,
                remoteSentDate: nil
            )
            conversation.lastMessage = lastMessage
            conversation.lastUpdate = Date()
        }
        return (conversation, lastMessage)
    }
}

private final class SnapshotRecorder {
    var snapshots = [ConversationListSnapshot]()

    var last: ConversationListSnapshot? {
        snapshots.last
    }

    func allSatisfy(_ predicate: (ConversationListSnapshot) -> Bool) -> Bool {
        snapshots.allSatisfy(predicate)
    }
}
