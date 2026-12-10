import ThreemaFramework
import UIKit

protocol ConversationSelecting: AnyObject {
    func didSelectConversation(conversation: ConversationEntity)

    func didSelectMessage(_ message: BaseMessageEntity, in conversation: ConversationEntity)
}

protocol ConversationListViewControllerDelegate: AnyObject, ConversationSelecting {
    func modalTriggered(_ modal: ConversationListModal)

    func previewViewController(for conversation: ConversationEntity) -> UIViewController?

    func didCommitPreview(_ viewController: UIViewController)

    /// Called when the list became empty and its configuration asks for it to be closed
    func listBecameEmpty()

    func willAppear()
    func willDisappear()
}
