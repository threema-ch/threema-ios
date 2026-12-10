import CoreData
import Testing
import ThreemaMacros
import UIKit
@testable import Threema
@testable import ThreemaFramework

@Suite("Conversation Cell Content Mapper Tests")
@MainActor
final class ConversationCellContentMapperTests {

    private let db: TestDatabase
    private let businessInjector: BusinessInjectorMock
    private let messageDraftStore: MessageDraftStoreMock

    init() {
        AppGroup.setGroupID("group.ch.threema") // THREEMA_GROUP_IDENTIFIER
        db = TestDatabase()
        businessInjector = BusinessInjectorMock(entityManager: db.entityManager)
        messageDraftStore = MessageDraftStoreMock()
    }

    // MARK: - Tests

    @Test("Basic 1:1 conversation with a last message maps all fields")
    func basicOneToOneWithLastMessage() {
        let conversation = makeOneToOne()

        let config = map(conversation)

        #expect(config.objectID == conversation.objectID)
        #expect(!config.isPrivate)
        #expect(!config.isPinned)
        #expect(!config.isTyping)
        #expect(config.badgeCount == 0)
        #expect(config.preview != nil)
        #expect(config.date != nil)
        #expect(!config.name.string.isEmpty)
        #expect(!config.accessibilityLabel.isEmpty)
    }

    @Test("Unread message count maps to the badge count")
    func unreadBadge() {
        let conversation = makeOneToOne(unreadMessageCount: 3)

        let config = map(conversation)

        #expect(config.badgeCount == 3)
    }

    @Test("A conversation marked as unread is announced as unread", arguments: [3, -1])
    func unreadAccessibilityLabel(unreadMessageCount: Int) {
        let conversation = makeOneToOne(unreadMessageCount: unreadMessageCount)

        let label = map(conversation).accessibilityLabel

        #expect(label.contains("\(#localize("unread")). "), "\(label)")
    }

    @Test("Pinned visibility maps to isPinned")
    func pinned() {
        let conversation = makeOneToOne(visibility: .pinned)

        let config = map(conversation)

        #expect(config.isPinned)
    }

    @Test("Private chats hide the preview content behind a lock symbol")
    func privateChatHidesPreviewContent() {
        let conversation = makeOneToOne(category: .private)

        let config = map(conversation)

        #expect(config.isPrivate)
        #expect(config.displayStateToken == "lock")
        #expect(config.displayStateImage != nil)
    }

    @Test("Typing state maps to isTyping")
    func typingIndicator() {
        let conversation = makeOneToOne(typing: true)

        let config = map(conversation)

        #expect(config.isTyping)
    }

    @Test("Typing is suppressed for private chats")
    func typingSuppressedForPrivateChat() {
        let conversation = makeOneToOne(typing: true, category: .private)

        let config = map(conversation)

        #expect(!config.isTyping)
    }

    @Test("No last message yields no preview and no date")
    func noLastMessageHasNoPreviewOrDate() {
        let conversation = makeOneToOne(withLastMessage: false)

        let config = map(conversation)

        #expect(config.preview == nil)
        #expect(config.date == nil)
    }

    @Test("A draft takes precedence over the last message")
    func draftTakesPrecedenceOverLastMessage() throws {
        let conversation = makeOneToOne()
        messageDraftStore.saveDraft(.text("Unsent draft"), for: conversation)

        let config = map(conversation)

        let preview = try #require(config.preview).string
        #expect(preview.contains("Unsent draft"), "\(preview)")
        #expect(!preview.contains("Hello World"), "\(preview)")
        #expect(config.date != nil)
    }

    @Test("A draft without a last message has a preview but no date")
    func draftWithoutLastMessageHasPreviewButNoDate() {
        let conversation = makeOneToOne(withLastMessage: false)
        messageDraftStore.saveDraft(.text("Unsent draft"), for: conversation)

        let config = map(conversation)

        #expect(config.preview != nil)
        #expect(config.date == nil)
    }

    @Test("Private chats show neither a draft nor a date")
    func privateChatHidesDraftAndDate() throws {
        let conversation = makeOneToOne(category: .private)
        messageDraftStore.saveDraft(.text("Unsent draft"), for: conversation)

        let config = map(conversation)

        let preview = try #require(config.preview).string
        #expect(preview == #localize("private_chat_label"))
        #expect(config.date == nil)
    }

    @Test("Private chats without a last message still show the private chat label")
    func privateChatWithoutLastMessageShowsLabel() throws {
        let conversation = makeOneToOne(category: .private, withLastMessage: false)

        let config = map(conversation)

        #expect(try #require(config.preview).string == #localize("private_chat_label"))
        #expect(config.date == nil)
    }

    @Test("The accessibility label of a private chat does not read out its draft")
    func privateChatAccessibilityLabelHidesDraft() {
        let conversation = makeOneToOne(category: .private)
        messageDraftStore.saveDraft(.text("Unsent draft"), for: conversation)

        let label = map(conversation).accessibilityLabel

        #expect(!label.contains("Unsent draft"), "\(label)")
        #expect(label.contains(#localize("private_chat_accessibility")), "\(label)")
    }

    @Test("The accessibility label of a draft announces it as a draft")
    func draftAccessibilityLabelAnnouncesDraft() {
        let conversation = makeOneToOne()
        messageDraftStore.saveDraft(.text("Unsent draft"), for: conversation)

        let label = map(conversation).accessibilityLabel

        #expect(label.contains("\(#localize("draft")). Unsent draft"), "\(label)")
    }

    @Test("Group call state is passed through unchanged")
    func groupCallStateIsPassedThrough() {
        let conversation = makeOneToOne()

        #expect(map(conversation).groupCall == nil)
        #expect(
            map(conversation, groupCall: .active(isJoined: true)).groupCall == .active(isJoined: true)
        )
    }

    @Test("Mapping the same conversation twice yields an equal profile picture")
    func profilePictureIsStableAcrossMappings() {
        let conversation = makeOneToOne()

        #expect(map(conversation).profilePicture == map(conversation).profilePicture)
    }

    // MARK: - Helpers

    private func map(
        _ conversation: ConversationEntity,
        groupCall: GroupCallCellState? = nil
    ) -> ConversationCellContentConfiguration {
        db.entityManager.performAndWait {
            ConversationCellContentMapper.make(
                from: conversation,
                businessInjector: self.businessInjector,
                messageDraftStore: self.messageDraftStore,
                groupCall: groupCall
            )
        }
    }

    private func makeOneToOne(
        typing: Bool = false,
        unreadMessageCount: Int = 0,
        category: ConversationEntity.Category = .default,
        visibility: ConversationEntity.Visibility = .default,
        withLastMessage: Bool = true
    ) -> ConversationEntity {
        var conversation: ConversationEntity!
        db.preparer.save {
            let contact = db.preparer.createContact(identity: "ECHOECHO", nickname: "Echo")
            conversation = db.preparer.createConversation(
                contactEntity: contact,
                typing: typing,
                unreadMessageCount: unreadMessageCount,
                category: category,
                visibility: visibility
            )
            if withLastMessage {
                let message = db.preparer.createTextMessage(
                    conversation: conversation,
                    text: "Hello World",
                    isOwn: false,
                    sender: contact,
                    remoteSentDate: Date()
                )
                conversation.lastMessage = message
            }
        }
        return conversation
    }
}
