import Foundation
import ThreemaFramework
import ThreemaMacros
import UIKit

struct ConversationListSwipeActionProvider {

    private let actions: ConversationListActions
    private let lockScreen: LockScreen
    private let presentingViewController: () -> UIViewController
    private let isAppInBackground: () -> Bool
    private let isPasscodeRequired: () -> Bool
    private let showPasscodeSettings: () -> Void

    init(
        actions: ConversationListActions,
        lockScreen: LockScreen,
        presentingViewController: @escaping () -> UIViewController,
        isAppInBackground: @escaping () -> Bool,
        isPasscodeRequired: @escaping () -> Bool,
        showPasscodeSettings: @escaping () -> Void
    ) {
        self.actions = actions
        self.lockScreen = lockScreen
        self.presentingViewController = presentingViewController
        self.isAppInBackground = isAppInBackground
        self.isPasscodeRequired = isPasscodeRequired
        self.showPasscodeSettings = showPasscodeSettings
    }

    // MARK: - Configurations

    func makeLeadingConfiguration(
        for conversation: ConversationEntity,
        isArchived: Bool
    ) -> UISwipeActionsConfiguration {
        if isArchived {
            let configuration = UISwipeActionsConfiguration(actions: [makePrivateAction(for: conversation)])
            configuration.performsFirstActionWithFullSwipe = false
            return configuration
        }

        return UISwipeActionsConfiguration(actions: [
            makeReadAction(for: conversation),
            makePinAction(for: conversation),
            makePrivateAction(for: conversation),
        ])
    }

    /// - Parameters:
    ///   - sourceView: Resolved when delete is tapped, as the cell can be reused while the actions are shown
    ///   - willDelete: Called when delete is tapped, before the confirmation is shown
    func makeTrailingConfiguration(
        for conversation: ConversationEntity,
        isArchived: Bool,
        sourceView: @escaping () -> UIView?,
        willDelete: @escaping () -> Void
    ) -> UISwipeActionsConfiguration {
        let deleteAction = makeDeleteAction(for: conversation, cell: sourceView, willDelete: willDelete)

        if isArchived {
            // The archived list shows icons only
            deleteAction.title = nil
            let configuration = UISwipeActionsConfiguration(
                actions: [makeUnarchiveAction(for: conversation), deleteAction]
            )
            configuration.performsFirstActionWithFullSwipe = true
            return configuration
        }

        return UISwipeActionsConfiguration(
            actions: [makeArchiveAction(for: conversation), deleteAction]
        )
    }

    // MARK: - Actions

    private func makeReadAction(for conversation: ConversationEntity) -> UIContextualAction {
        let hasUnread = conversation.unreadMessageCount.intValue != 0
        let unreadTitle: String =
            if hasUnread {
                #localize("read")
            }
            else {
                #localize("unread")
            }

        let readAction = UIContextualAction(
            style: .normal,
            title: nil,
            handler: { _, _, handler in
                if hasUnread {
                    Task {
                        await actions.read(
                            conversation,
                            isAppInBackground: isAppInBackground()
                        )
                    }
                }
                else {
                    actions.unread(conversation)
                }

                handler(true)
            }
        )

        if hasUnread {
            readAction.image = UIImage(systemName: "eye.fill")
        }
        else {
            readAction.image = UIImage(systemName: "envelope.badge.fill")
        }
        readAction.title = unreadTitle
        readAction.accessibilityLabel = unreadTitle
        readAction.backgroundColor = UIColor.systemBlue
        return readAction
    }

    private func makePinAction(for conversation: ConversationEntity) -> UIContextualAction {
        let isPinned = conversation.conversationVisibility == .pinned
        let pinTitle: String =
            if isPinned {
                #localize("unpin")
            }
            else {
                #localize("pin")
            }

        let pinAction = UIContextualAction(style: .normal, title: nil) { _, _, handler in
            if isPinned {
                actions.unpin(conversation)
            }
            else {
                actions.pin(conversation)
            }

            handler(true)
        }

        if isPinned {
            pinAction.image = UIImage(systemName: "pin.slash.fill")
        }
        else {
            pinAction.image = UIImage(systemName: "pin.fill")
        }

        pinAction.title = pinTitle
        pinAction.accessibilityLabel = pinTitle
        pinAction.backgroundColor = .pin
        return pinAction
    }

    private func makeArchiveAction(for conversation: ConversationEntity) -> UIContextualAction {
        let archiveAction = UIContextualAction(style: .normal, title: nil) { _, _, handler in
            UserReminder.maybeShowArchiveInfo(on: presentingViewController())
            actions.archive(conversation)
            handler(true)
        }

        archiveAction.image = UIImage(systemName: "archivebox.fill")
        archiveAction.title = #localize("archive")
        archiveAction.accessibilityLabel = #localize("archive")
        archiveAction.backgroundColor = .systemGray
        return archiveAction
    }

    private func makeUnarchiveAction(for conversation: ConversationEntity) -> UIContextualAction {
        let unarchiveAction = UIContextualAction(style: .normal, title: nil) { _, _, handler in
            actions.unarchive(conversation)
            handler(true)
        }

        unarchiveAction.image = UIImage(resource: .threemaArchiveboxSlashFill)
        unarchiveAction.accessibilityLabel = #localize("unarchive")
        unarchiveAction.backgroundColor = .systemGray
        return unarchiveAction
    }

    private func makeDeleteAction(
        for conversation: ConversationEntity,
        cell: @escaping () -> UIView?,
        willDelete: @escaping () -> Void
    ) -> UIContextualAction {
        // Not `.destructive`: tapping a destructive action expands it over the whole row before the confirmation
        // sheet is shown, which on iPad moves the row out and stretches the other actions.
        let deleteAction = UIContextualAction(style: .normal, title: nil) { _, _, handler in
            let owner = presentingViewController()

            if conversation.conversationCategory == .private {
                UserReminder.maybeShowDeletePrivateChatInfoOnViewController(on: owner)
            }

            willDelete()

            DeleteConversationAction.execute(
                for: conversation,
                owner: owner,
                anchorView: cell() ?? owner.view,
                onCompletion: handler
            )
        }

        deleteAction.image = UIImage(systemName: "trash.fill")
        deleteAction.title = #localize("delete")
        deleteAction.accessibilityLabel = #localize("delete")
        deleteAction.backgroundColor = .systemRed
        return deleteAction
    }

    private func makePrivateAction(for conversation: ConversationEntity) -> UIContextualAction {
        let isPrivate = conversation.conversationCategory == .private

        let privateAction = UIContextualAction(style: .normal, title: nil) { _, _, handler in
            guard isPasscodeRequired() else {
                presentNoPasscodeAlert()
                handler(true)
                return
            }

            if isPrivate {
                lockScreen.presentLockScreenView(
                    viewController: presentingViewController(),
                    enteredCorrectly: {
                        actions.makeNotPrivate(conversation)
                    }
                )
            }
            else {
                presentMakePrivateAlert(for: conversation)
            }

            handler(true)
        }

        let privateTitle: String

        if isPrivate {
            privateTitle = #localize("remove_private")
            privateAction.image = UIImage(systemName: "lock.slash.fill")
        }
        else {
            privateTitle = #localize("make_private")
            privateAction.image = UIImage(systemName: "lock.fill")
        }
        privateAction.title = privateTitle
        privateAction.accessibilityLabel = privateTitle
        privateAction.backgroundColor = .systemGray

        return privateAction
    }

    // MARK: - Alerts

    private func presentNoPasscodeAlert() {
        UIAlertTemplate.showAlert(
            owner: presentingViewController(),
            title: #localize("privateChat_alert_title"),
            message: #localize("privateChat_code_alert_message"),
            titleOk: #localize("privateChat_code_alert_confirm"),
            actionOk: { _ in
                showPasscodeSettings()
            }
        )
    }

    private func presentMakePrivateAlert(for conversation: ConversationEntity) {
        UIAlertTemplate.showAlert(
            owner: presentingViewController(),
            title: #localize("privateChat_set_alert_title"),
            message: #localize("privateChat_set_alert_message"),
            titleOk: #localize("make_private"),
            actionOk: { _ in
                actions.makePrivate(conversation)
            }
        )
    }
}
