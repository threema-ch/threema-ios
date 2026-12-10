import CocoaLumberjackSwift
import Coordinator
import CoreData
import Foundation
import ThreemaFramework
import ThreemaMacros
import UIKit

final class ConversationListCoordinator: NSObject, Coordinator, ChatViewControllerConversationDeletedDelegate {

    // MARK: Internal destination

    enum InternalDestination: Hashable {
        case conversation(NSManagedObjectID)
        case archivedConversationList
    }

    /// The passcode prompt shown before a private chat opens
    private enum PasscodePrompt {
        /// Unlock with the existing passcode; passes right away if none is set
        case authentication
        /// Create a passcode, as none is set
        case creation
    }

    // MARK: - Coordinator

    var childCoordinators = [any Coordinator]()
    var rootViewController: UIViewController {
        splitViewController
    }

    /// The tab's content: this coordinator's navigation controller as the primary column and a detail column
    /// owned by the split view. Installed as the tab's root by `AppCoordinator`.
    private(set) lazy var splitViewController = ThreemaTabSplitViewController(
        tab: .conversations,
        primaryNavigationController: rootNavigationController
    )

    private let router = NavigationRouter()

    /// Regular width only: renders primary-column destinations (the archived
    /// list) on top of the conversation list in the primary column, while
    /// `router` renders conversations in the secondary column. Holds an empty
    /// path in collapsed width.
    private let primaryRouter = NavigationRouter()

    /// `true` while bound for regular width, where the path is split across the
    /// two columns (see `rendersInPrimaryColumn`).
    private var isRegularBound = false

    private let conversationListViewControllerFactory: ConversationListViewControllerFactory
    private lazy var conversationListViewController: ConversationListViewController =
        conversationListViewControllerFactory.makeActive(
            actionDelegate: self,
            delegate: self
        )

    // MARK: - Dependencies

    private let businessInjector: any BusinessInjectorProtocol
    private let appFlavorService: any AppFlavorServiceProtocol
    private let modalRouter: any ModalRouterProtocol
    private let lockScreen = LockScreen(isLockScreenController: false)
    private let isAppInBackground: () -> Bool
    private lazy var actions = ConversationListActions(businessInjector: businessInjector)

    private lazy var swipeActionProvider = ConversationListSwipeActionProvider(
        actions: actions,
        lockScreen: lockScreen,
        presentingViewController: { [rootNavigationController] in
            rootNavigationController
        },
        isAppInBackground: { [weak self] in
            self?.isAppInBackground() == true
        },
        isPasscodeRequired: { [weak self] in
            self?.isPasscodeRequired() == true
        },
        showPasscodeSettings: { [weak self] in
            self?.showPasscodeSettings()
        }
    )

    private lazy var rootNavigationController = StatusNavigationController()

    private let viewControllerForDestination: (
        InternalDestination,
        ShowConversationInformation?
    ) -> UIViewController?
    private let viewControllerForModal: (ConversationListModal) -> UIViewController?
    private let isPasscodeRequired: () -> Bool
    private let conversationStore: any ConversationStoreProtocol
    private lazy var passcodeRouter: any PasscodeRouterProtocol = PasscodeRouter(
        lockScreen: LockScreen(isLockScreenController: false),
        isPasscodeRequired: { [weak self] in
            self?.isPasscodeRequired() == true
        }(),
        // Prompts are presented in the current context (see `authenticateThenShow`).
        // Expanded: the column the chats are shown in, so the prompt covers the
        // detail column and the list stays visible. Collapsed: the tab bar
        // controller, so the prompt covers the tab bar as well; a column
        // presentation would sit below the floating bar, as the list defines the
        // presentation context.
        rootViewController: { [weak self] in
            guard let self else {
                fatalError("ConversationListCoordinator is gone while a passcode prompt is requested.")
            }

            if splitViewController.isCompactLayout, let tabBarController = splitViewController.tabBarController {
                return tabBarController
            }
            return splitViewController.modalPresenter
        }()
    )

    /// The passcode prompt on screen: where it was presented, and how to ask
    /// again. A collapse takes the secondary column off screen while UIKit
    /// still counts the prompt as presented there, and presenting the shared
    /// prompt again from another presenter raises; `bindCompact` moves it.
    private var openPasscodePrompt: (presenter: UIViewController, request: () -> Void)?

    /// Per-show chat configuration (precomposed text, image, scroll target).
    /// Set right before the path changes and consumed when the router
    /// materializes the chat screen.
    private var pendingInformation: ShowConversationInformation?

    var selectedConversation: ConversationEntity? {
        conversationListViewController.selectedConversation
    }

    /// The chat screen currently materialized for the path, if any.
    private var shownChatViewController: ChatViewController? {
        for destination in path.reversed() {
            if case .conversation = destination,
               let chatViewController = router.materializedViewController(
                   for: AnyHashable(destination)
               ) as? ChatViewController {
                return chatViewController
            }
        }
        return nil
    }

    private var archivedListViewController: ConversationListViewController? {
        let destination = AnyHashable(InternalDestination.archivedConversationList)
        let viewController = primaryRouter.materializedViewController(for: destination)
            ?? router.materializedViewController(for: destination)
        return viewController as? ConversationListViewController
    }

    init(
        conversationListViewControllerFactory: ConversationListViewControllerFactory,
        viewControllerForDestination: @escaping (
            InternalDestination,
            ShowConversationInformation?
        ) -> UIViewController?,
        viewControllerForModal: @escaping (ConversationListModal) -> UIViewController?,
        isPasscodeRequired: @autoclosure @escaping () -> Bool,
        businessInjector: any BusinessInjectorProtocol,
        appFlavorService: any AppFlavorServiceProtocol,
        modalRouter: any ModalRouterProtocol,
        isAppInBackground: @autoclosure @escaping () -> Bool,
        conversationStore: any ConversationStoreProtocol
    ) {
        self.conversationListViewControllerFactory = conversationListViewControllerFactory
        self.viewControllerForDestination = viewControllerForDestination
        self.viewControllerForModal = viewControllerForModal
        self.isPasscodeRequired = isPasscodeRequired
        self.businessInjector = businessInjector
        self.appFlavorService = appFlavorService
        self.modalRouter = modalRouter
        self.isAppInBackground = isAppInBackground
        self.conversationStore = conversationStore
        super.init()

        // The split view hides the tab bar from the primary column's callbacks, then forwards them here.
        router.delegate = self
        router.forwardDelegate = splitViewController
        primaryRouter.delegate = self
        primaryRouter.forwardDelegate = splitViewController
        splitViewController.navigationDelegate = self
    }

    /// `.archivedConversationList` is a list-type destination: in regular width
    /// it renders in the primary column (pushed onto the conversation list),
    /// while conversations render in the secondary column.
    private static func rendersInPrimaryColumn(_ destination: InternalDestination) -> Bool {
        destination == .archivedConversationList
    }

    // MARK: - Presentation

    func start() {
        /// The split view is installed as this tab's root by ``AppCoordinator``'s
        /// `configureTabBarController`; nothing is presented here. The split view
        /// binds the routers on appearance and on collapse/expand.
        let rootVC: UIViewController = conversationListViewController
        rootNavigationController.setViewControllers(
            [rootVC],
            animated: false
        )
        splitViewController.routerHandle = routerHandle
    }

    func finish() {
        primaryRouter.unbind()
        router.unbind()
        for child in childCoordinators {
            child.finish()
        }
        childCoordinators.removeAll()
    }

    func show(conversation: ConversationEntity, information: ShowConversationInformation? = nil) {
        let destination = InternalDestination.conversation(conversation.objectID)
        let target: [InternalDestination] =
            conversation.conversationVisibility == .archived
                ? [.archivedConversationList, destination]
                : [destination]

        // Already showing this chat, and nothing forces a reopen (which is needed
        // to update the chat bar with precomposed text, images, …).
        guard path != target || information?.forceReopenChat == true else {
            return
        }

        if information?.forceReopenChat == true {
            router.invalidateMaterializedScreen(for: AnyHashable(destination))
        }

        pendingInformation = information

        if conversation.conversationCategory == .private {
            showPrivateChat(target: target)
        }
        else {
            setPath(target, animated: true)
        }
    }

    func showArchivedConversationList() {
        // Regular width: keep an open conversation in the path — it stays
        // visible in the secondary column until another conversation is
        // selected. In compact width the archived list always replaces the
        // whole stack.
        let openConversations = isRegularBound
            ? path.filter {
                if case .conversation = $0 {
                    return true
                }
                return false
            }
            : []
        setPath([.archivedConversationList] + openConversations, animated: true)
    }

    func resetSelection() {
        setPath([], animated: false)
    }

    func dismissPresentedViewController(animated: Bool = true) {
        rootViewController.dismiss(animated: animated)
    }

    // MARK: - Private chats

    private func showPrivateChat(target: [InternalDestination]) {
        guard isPasscodeRequired() else {
            createPasscodeThenShow(target)
            return
        }
        authenticateThenShow(target)
    }

    /// Private chats without a passcode exist after a Safe restore. They open only after a passcode is created;
    /// declining turns all of them into regular chats, as private chats require a passcode.
    private func createPasscodeThenShow(_ target: [InternalDestination]) {
        UIAlertTemplate.showAlert(
            owner: rootNavigationController,
            title: #localize("privateChat_alert_title"),
            message: String.localizedStringWithFormat(
                #localize("privateChat_setup_alert_message"),
                TargetManager.localizedAppName
            ),
            titleOk: #localize("privateChat_code_alert_confirm"),
            actionOk: { [weak self] _ in
                self?.presentPasscodePrompt(
                    .creation,
                    onCancel: { [weak self] in
                        self?.unmarkAllPrivateConversations()
                    },
                    onSuccess: { [weak self] in
                        self?.setPath(target, animated: true)
                    }
                )
            },
            actionCancel: { [weak self] _ in
                self?.unmarkAllPrivateConversations()
            }
        )
    }

    private func unmarkAllPrivateConversations() {
        conversationStore.unmarkAllPrivateConversations()
        clearSelectionHighlight()
    }

    /// Guard-then-mutate: the path only changes after authentication succeeded,
    /// so cancelling requires no rollback.
    private func authenticateThenShow(_ target: [InternalDestination]) {
        requireAuthentication(
            onCancel: { [weak self] in
                // The path never changed — just clear the row highlight from the tap.
                self?.clearSelectionHighlight()
            },
            onSuccess: { [weak self] in
                self?.setPath(target, animated: true)
            }
        )
    }

    private func clearSelectionHighlight() {
        conversationListViewController.removeSelectedConversation()
        conversationListViewController.setSelection(for: nil)
        archivedListViewController?.removeSelectedConversation()
        archivedListViewController?.setSelection(for: nil)
    }

    private func requireAuthentication(
        onCancel: @escaping () -> Void,
        onSuccess: @escaping () -> Void
    ) {
        presentPasscodePrompt(.authentication, onCancel: onCancel, onSuccess: onSuccess)
    }

    /// Presents the passcode prompt in the current context and records it as
    /// `openPasscodePrompt` until it is answered.
    private func presentPasscodePrompt(
        _ prompt: PasscodePrompt,
        onCancel: @escaping () -> Void,
        onSuccess: @escaping () -> Void
    ) {
        openPasscodePrompt = (
            presenter: passcodeRouter.rootViewController(),
            request: { [weak self] in
                self?.presentPasscodePrompt(prompt, onCancel: onCancel, onSuccess: onSuccess)
            }
        )
        let answeredCancel = { [weak self] in
            self?.openPasscodePrompt = nil
            onCancel()
        }
        let answeredSuccess = { [weak self] in
            self?.openPasscodePrompt = nil
            onSuccess()
        }

        switch prompt {
        case .authentication:
            passcodeRouter.requireAuthenticationIfNeeded(
                style: .currentContext,
                onCancel: answeredCancel,
                onSuccess: answeredSuccess
            )
        case .creation:
            passcodeRouter.requirePasscode(
                style: .currentContext,
                onCancel: answeredCancel,
                onSuccess: answeredSuccess
            )
        }
    }

    /// Asks again on the current presenter if the open prompt was presented
    /// on another one (the secondary column, before a collapse).
    private func moveOpenPasscodePromptToCurrentPresenter() {
        guard
            let openPasscodePrompt,
            openPasscodePrompt.presenter !== passcodeRouter.rootViewController(),
            let prompt = openPasscodePrompt.presenter.presentedViewController
        else {
            return
        }

        self.openPasscodePrompt = nil
        prompt.dismiss(animated: false, completion: openPasscodePrompt.request)
    }

    private func dismissPasscodeIfNeeded() {
        guard
            !splitViewController.isCollapsed,
            selectedConversation?.conversationCategory == .private
        else {
            return
        }

        passcodeRouter.rootViewController().presentedViewController?
            .dismiss(animated: false)
        openPasscodePrompt = nil
        resetSelection()
    }

    // MARK: - Router binding

    /// Hooks for the tab's split view (binding on appearance, collapse, expand)
    /// and the tab bar controller (re-authentication on return, memory warnings).
    var routerHandle: RouterManagedTabHandle {
        RouterManagedTabHandle(
            deactivate: { [weak self] in
                self?.primaryRouter.unbind()
                self?.router.unbind()
            },
            activateCompact: { [weak self] in
                self?.bindCompact()
            },
            activateRegular: { [weak self] column in
                self?.bindRegular(into: column)
            },
            reauthenticateProtectedDestinations: { [weak self] in
                guard
                    let self,
                    shownChatViewController?.conversation.conversationCategory == .private
                else {
                    return
                }
                // The private chat stays in place behind the prompt; cancelling
                // closes it but keeps the list part of the path (e.g. the
                // archived list). (With no passcode set this succeeds
                // immediately.)
                requireAuthentication(
                    onCancel: { [weak self] in
                        guard let self else {
                            return
                        }
                        let trimmed = path.filter {
                            if case .conversation = $0 {
                                return false
                            }
                            return true
                        }
                        setPath(trimmed, animated: false)
                    },
                    onSuccess: { }
                )
            },
            releaseMaterializedScreens: { [weak self] in
                guard let self else {
                    return
                }

                // Keep a private chat materialized: the re-authentication on
                // tab return derives the privacy from the materialized screen —
                // releasing it would re-show the chat without a passcode prompt.
                guard shownChatViewController?.conversation.conversationCategory != .private else {
                    return
                }

                // Inactive tabs stay bound: unbind first so the release frees the
                // screens, then reset both columns to their roots. The next
                // appearance rebinds and re-materializes the stack from the path.
                primaryRouter.unbind()
                router.unbind()
                router.releaseMaterializedScreens()
                primaryRouter.releaseMaterializedScreens()
                rootNavigationController.setViewControllers(
                    [conversationListViewController],
                    animated: false
                )
                splitViewController.resetSecondaryColumn()
            }
        )
    }

    /// Collapsed width: the whole stack lives in the tab's own navigation
    /// controller, rooted in the conversation list.
    private func bindCompact() {
        // Merge the two columns' paths back into the single compact stack
        // (primary-column destinations, e.g. the archived list, stay in front).
        let combined = path
        isRegularBound = false

        // Unbind before re-distributing the paths — a router can still be bound
        // here (collapse activates without a prior deactivate), and setting a
        // path on a bound router would materialize it into the old column.
        primaryRouter.unbind()
        router.unbind()

        primaryRouter.setPath([], animated: false)
        router.setPath(combined.map { AnyHashable($0) }, animated: false)

        router.bind(
            to: rootNavigationController,
            rootViewController: conversationListViewController
        ) { [weak self] destination in
            self?.makeScreen(destination)
        }

        scheduleSelectionSync()
        moveOpenPasscodePromptToCurrentPresenter()
    }

    /// Regular width: the path is split across the columns. List-type
    /// destinations (the archived list) stay in the primary column on top of the
    /// conversation list; conversations render in the secondary column, rooted in
    /// a placeholder. An empty path shows just list and placeholder.
    private func bindRegular(into column: TabSecondaryColumn) {
        let combined = path
        isRegularBound = true

        // Unbind before re-distributing the paths — a router can still be bound
        // here (repeated activation), and setting a path on a bound router would
        // materialize it into the old column.
        primaryRouter.unbind()
        router.unbind()

        primaryRouter.setPath(
            combined.filter(Self.rendersInPrimaryColumn).map { AnyHashable($0) },
            animated: false
        )
        router.setPath(
            combined.filter { !Self.rendersInPrimaryColumn($0) }.map { AnyHashable($0) },
            animated: false
        )

        primaryRouter.bind(
            to: rootNavigationController,
            rootViewController: conversationListViewController
        ) { [weak self] destination in
            self?.makeScreen(destination)
        }

        router.bind(
            to: column.navigationController,
            rootViewController: column.placeholderViewController,
            rootMode: .placeholder
        ) { [weak self] destination in
            self?.makeScreen(destination)
        }

        scheduleSelectionSync()
    }

    /// While the collapse/expand transition that triggered a (re)bind is running,
    /// `isCollapsed` still reports the old value and the appearance callbacks
    /// fired during it clear the list selection. Re-derive the selection once the
    /// transition has settled.
    private func scheduleSelectionSync() {
        DispatchQueue.main.async { [weak self] in
            self?.syncSelection()
        }
    }

    private func makeScreen(_ destination: AnyHashable) -> UIViewController? {
        guard let destination = destination as? InternalDestination else {
            return nil
        }

        switch destination {
        case .conversation:
            // Consume the per-show configuration when the chat screen is actually
            // materialized — which can be later than `setPath` (e.g. a cold-start
            // deep link stores the path before the router is first bound).
            let information = pendingInformation
            pendingInformation = nil
            return viewControllerForDestination(destination, information)

        case .archivedConversationList:
            return viewControllerForDestination(destination, nil)
        }
    }

    // MARK: - Selection sync

    private func syncSelection() {
        // Loading the view outside a window (e.g. cold-start deep link) can hang the layout. The selection is
        // restored in `viewWillAppear` anyway.
        guard conversationListViewController.isViewLoaded else {
            return
        }

        if !splitViewController.isCollapsed {
            let conversation = shownChatViewController?.conversation
            conversationListViewController.selectionManager.allowSelectionSetting = true
            conversationListViewController.setSelection(for: conversation)
            archivedListViewController?.setSelection(for: conversation)
        }
        else {
            conversationListViewController.removeSelectedConversation()
        }
    }
}

// MARK: - PathCoordinator

extension ConversationListCoordinator: PathCoordinator {

    /// Derived from the routers — there is no separate state to keep in sync.
    /// In regular width the path is split across the columns; primary-column
    /// destinations (the archived list) always precede the conversations.
    var path: [InternalDestination] {
        (primaryRouter.path + router.path).compactMap { $0 as? InternalDestination }
    }

    func setPath(_ path: [InternalDestination], animated: Bool) {
        if isRegularBound {
            primaryRouter.setPath(
                path.filter(Self.rendersInPrimaryColumn).map { AnyHashable($0) },
                animated: animated
            )
            router.setPath(
                path.filter { !Self.rendersInPrimaryColumn($0) }.map { AnyHashable($0) },
                animated: animated
            )
        }
        else {
            router.setPath(path.map { AnyHashable($0) }, animated: animated)
        }
        syncSelection()
    }
}

// MARK: - NavigationRouterDelegate

extension ConversationListCoordinator: NavigationRouterDelegate {

    /// The user popped (back button, swipe, tab re-tap pop-to-root): the path is
    /// already trimmed, only the list selection needs a refresh.
    func router(_ router: NavigationRouter, didPopTo path: [AnyHashable]) {
        syncSelection()
    }
}

// MARK: - UINavigationControllerDelegate

extension ConversationListCoordinator: UINavigationControllerDelegate {

    /// Forwarded by the router (which owns the delegate slot while bound) to keep
    /// the status navigation bar content up to date.
    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        (navigationController as? StatusNavigationController)?.updateNavigationBarContent()
    }
}

// MARK: - ConversationListViewControllerDelegate

extension ConversationListCoordinator: ConversationListViewControllerDelegate {
    func didSelectConversation(conversation: ConversationEntity) {
        if conversation.conversationVisibility == .archived {
            conversationListViewController.selectionManager.removeSelection()
        }

        show(conversation: conversation)
    }

    func didSelectMessage(_ message: BaseMessageEntity, in conversation: ConversationEntity) {
        show(
            conversation: conversation,
            information: ShowConversationInformation(
                conversation: conversation,
                messageObjectID: message.objectID
            )
        )
    }

    func modalTriggered(_ modal: ConversationListModal) {
        guard let viewController = viewControllerForModal(modal) else {
            return
        }

        rootViewController.present(viewController, animated: true)
    }

    func previewViewController(for conversation: ConversationEntity) -> UIViewController? {
        let chatViewController = viewControllerForDestination(
            .conversation(conversation.objectID),
            nil
        ) as? ChatViewController
        chatViewController?.userInterfaceMode = .preview
        return chatViewController
    }

    func didCommitPreview(_ viewController: UIViewController) {
        guard let chatViewController = viewController as? ChatViewController else {
            return
        }

        chatViewController.userInterfaceMode = .default
        didSelectConversation(conversation: chatViewController.conversation)
    }

    /// Only closes the archived list while it is the topmost screen of its column
    func listBecameEmpty() {
        let isTopmostInItsColumn =
            if isRegularBound {
                primaryRouter.path.last as? InternalDestination == .archivedConversationList
            }
            else {
                router.path.last as? InternalDestination == .archivedConversationList
            }

        guard isTopmostInItsColumn else {
            return
        }

        setPath(
            path.filter { $0 != .archivedConversationList },
            animated: true
        )
    }

    func willAppear() {
        syncSelection()
    }

    func willDisappear() {
        dismissPasscodeIfNeeded()
    }

    // MARK: - ChatViewControllerConversationDeletedDelegate

    func chatViewControllerConversationWasDeleted(
        _ chatViewController: ChatViewController
    ) {
        // Dismiss anything presented on top (e.g. single/group details, share sheets)
        chatViewController.presentedViewController?.dismiss(animated: false)

        if !splitViewController.isCollapsed {
            // Expanded: clear coordinator state and reset the secondary column.
            resetSelection()
        }
        else {
            // iOS (collapsed): pop from the nav stack
            chatViewController.navigationController?
                .popViewController(animated: true)
        }
    }
}

// MARK: - ConversationListActionDelegate

extension ConversationListCoordinator: ConversationListActionDelegate {
    func archivedChatsTriggered() {
        showArchivedConversationList()
    }

    func readAllTriggered() {
        Task {
            await actions.readAll(isAppInBackground: isAppInBackground())
        }
    }

    func makeLeadingSwipeActions(
        for conversation: ConversationEntity,
        isArchived: Bool
    ) -> UISwipeActionsConfiguration? {
        swipeActionProvider.makeLeadingConfiguration(for: conversation, isArchived: isArchived)
    }

    func makeTrailingSwipeActions(
        for conversation: ConversationEntity,
        isArchived: Bool,
        sourceView: @escaping () -> UIView?,
        willDelete: @escaping () -> Void
    ) -> UISwipeActionsConfiguration? {
        swipeActionProvider.makeTrailingConfiguration(
            for: conversation,
            isArchived: isArchived,
            sourceView: sourceView,
            willDelete: willDelete
        )
    }

    func toolbarReadTapped(selectedConversations: [ConversationEntity]) {
        let hasUnread = selectedConversations.contains { $0.unreadMessageCount != 0 }
        if hasUnread {
            actions.read(selectedConversations, isAppInBackground: isAppInBackground())
        }
        else {
            actions.unread(selectedConversations)
        }
    }

    func toolbarArchiveTapped(selectedConversations: [ConversationEntity]) {
        actions.archive(selectedConversations)
    }

    func toolbarUnarchiveTapped(selectedConversations: [ConversationEntity]) {
        actions.unarchive(selectedConversations)
    }

    private func showPasscodeSettings() {
        modalRouter.present(
            KKPasscodeSettingsViewController(style: .insetGrouped),
            animated: true
        )
    }
}
