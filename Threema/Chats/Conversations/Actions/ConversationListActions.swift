import Foundation
import ThreemaFramework

struct ConversationListActions {

    private let conversationActions: ConversationActions
    private let conversationStore: any ConversationStoreProtocol

    init(businessInjector: any BusinessInjectorProtocol) {
        self.conversationActions = ConversationActions(businessInjector: businessInjector)
        self.conversationStore = businessInjector.conversationStore
    }

    // MARK: - Read state

    func read(_ conversation: ConversationEntity, isAppInBackground: Bool) async {
        await conversationActions.read(conversation, isAppInBackground: isAppInBackground)
    }

    func unread(_ conversation: ConversationEntity) {
        conversationActions.unread(conversation)
    }

    func read(_ conversations: [ConversationEntity], isAppInBackground: Bool) {
        for conversation in conversations.reversed() {
            Task {
                await read(conversation, isAppInBackground: isAppInBackground)
            }
        }
    }

    func unread(_ conversations: [ConversationEntity]) {
        for conversation in conversations.reversed() {
            unread(conversation)
        }
    }

    func readAll(isAppInBackground: Bool) async {
        await conversationActions.readAll(isAppInBackground: isAppInBackground)
    }

    // MARK: - Archiving

    func archive(_ conversation: ConversationEntity) {
        conversationActions.archive(conversation)
    }

    func unarchive(_ conversation: ConversationEntity) {
        conversationActions.unarchive(conversation)
    }

    func archive(_ conversations: [ConversationEntity]) {
        for conversation in conversations.reversed() {
            archive(conversation)
        }
    }

    func unarchive(_ conversations: [ConversationEntity]) {
        for conversation in conversations.reversed() {
            unarchive(conversation)
        }
    }

    // MARK: - Pinning

    func pin(_ conversation: ConversationEntity) {
        conversationStore.pin(conversation)
    }

    func unpin(_ conversation: ConversationEntity) {
        conversationStore.unpin(conversation)
    }

    // MARK: - Private chats

    func makePrivate(_ conversation: ConversationEntity) {
        conversationStore.makePrivate(conversation)
    }

    func makeNotPrivate(_ conversation: ConversationEntity) {
        conversationStore.makeNotPrivate(conversation)
    }
}
