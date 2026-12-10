import ThreemaFramework
import UIKit

protocol ConversationListActionDelegate: AnyObject {

    /// Active list only
    func archivedChatsTriggered()

    /// Active list only
    func readAllTriggered()

    func makeLeadingSwipeActions(
        for conversation: ConversationEntity,
        isArchived: Bool
    ) -> UISwipeActionsConfiguration?

    func makeTrailingSwipeActions(
        for conversation: ConversationEntity,
        isArchived: Bool,
        sourceView: @escaping () -> UIView?,
        willDelete: @escaping () -> Void
    ) -> UISwipeActionsConfiguration?

    func toolbarReadTapped(selectedConversations: [ConversationEntity])

    func toolbarArchiveTapped(selectedConversations: [ConversationEntity])

    /// Archived list only
    func toolbarUnarchiveTapped(selectedConversations: [ConversationEntity])
}
