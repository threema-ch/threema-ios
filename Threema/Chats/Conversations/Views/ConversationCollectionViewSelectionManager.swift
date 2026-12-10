import CocoaLumberjackSwift
import ThreemaFramework
import UIKit

final class ConversationCollectionViewSelectionManager {

    // MARK: - Properties

    /// The row is looked up by its object ID on use, as rows move when the list changes
    private(set) var selectedConversation: ConversationEntity?
    var allowSelectionSetting = true

    private weak var collectionView: UICollectionView?
    private let indexPathForItem: (NSManagedObjectID) -> IndexPath?
    private let isRegularSizeClass: () -> Bool
    private let clearsSelectionOnViewWillAppear: (Bool) -> Void

    // MARK: - Lifecycle

    init(
        collectionView: UICollectionView,
        indexPathForItem: @escaping (NSManagedObjectID) -> IndexPath?,
        isRegularSizeClass: @escaping () -> Bool,
        clearsSelectionOnViewWillAppear: @escaping (Bool) -> Void
    ) {
        self.collectionView = collectionView
        self.indexPathForItem = indexPathForItem
        self.isRegularSizeClass = isRegularSizeClass
        self.clearsSelectionOnViewWillAppear = clearsSelectionOnViewWillAppear
    }

    // MARK: - Selection

    func select(conversation: ConversationEntity) {
        selectedConversation = conversation
    }

    func setSelection(for conversation: ConversationEntity?) {
        guard
            let conversation,
            let indexPath = indexPathForItem(conversation.objectID)
        else {
            deselectAll(animated: true)
            return
        }

        selectedConversation = conversation

        collectionView?.selectItem(
            at: indexPath,
            animated: true,
            scrollPosition: []
        )

        DDLogInfo(
            "New selected conversation at: \(String(describing: indexPath))"
        )
    }

    /// Only regular width shows the open chat as selected row
    func selectItemIfNeeded() {
        guard isRegularSizeClass(),
              let selectedConversation,
              let indexPath = indexPathForItem(selectedConversation.objectID) else {
            return
        }

        collectionView?.selectItem(
            at: indexPath,
            animated: false,
            scrollPosition: []
        )
    }

    func removeSelection() {
        selectedConversation = nil
        deselectAll(animated: false)
    }

    func clearSelectionIfNeeded(for objectID: NSManagedObjectID) {
        guard selectedConversation?.objectID == objectID else {
            return
        }

        selectedConversation = nil
    }

    // MARK: - View Lifecycle Support

    func handleViewWillAppear() {
        if allowSelectionSetting {
            clearsSelectionOnViewWillAppear(!isRegularSizeClass())
        }

        if isRegularSizeClass() {
            setSelection(for: selectedConversation)
        }
        else {
            selectedConversation = nil
        }
    }

    // MARK: - Private

    private func deselectAll(animated: Bool) {
        collectionView?.indexPathsForSelectedItems?.forEach {
            collectionView?.deselectItem(at: $0, animated: animated)
        }
    }
}
