import CocoaLumberjackSwift
import MBProgressHUD
import SwiftUI
import ThreemaMacros
import UIKit

// MARK: - GroupDetailsDataSource.Configuration

extension GroupDetailsDataSource {
    struct Configuration {
        /// Number of members shown directly in details
        let maxNumberOfMembersShownInline = 5
        
        /// Reduced alpha if creator left group
        static let leftAlpha: CGFloat = 0.5
    }
}

/// Data source for `GroupDetailsViewController`
final class GroupDetailsDataSource: UITableViewDiffableDataSource<GroupDetails.Section, GroupDetails.Row> {
    
    /// Increase counter if tap happened that eventually should show group debug infos
    var showDebugInfoTapCounter = 0 {
        didSet {
            if showDebugInfo {
                reload(sections: [.debugInfo])
            }
        }
    }
    
    // MARK: - Properties
    
    private let displayMode: GroupDetails.DisplayMode

    private let group: ThreemaFramework.Group
    private let conversation: ConversationEntity
    
    private weak var groupDetailsViewController: GroupDetailsViewController?
    private weak var tableView: UITableView?
    
    private lazy var businessInjector = BusinessInjector.ui
    private lazy var mdmSetup = MDMSetup()
    private lazy var conversationExporter: ConversationExporter? = {
        guard let groupDetailsViewController else {
            return nil
        }
        
        return ConversationExporter(
            viewController: groupDetailsViewController,
            conversationObjectID: conversation.objectID,
            withMedia: false
        )
    }()
    
    /// Only set while the media browser is presented
    private var mediaBrowserCoordinator: MediaBrowserCoordinator?
    
    private lazy var photoBrowserWrapper: MWPhotoBrowserWrapper? = {
        if let viewController = groupDetailsViewController {
            return MWPhotoBrowserWrapper(
                for: conversation,
                in: viewController,
                entityManager: self.businessInjector.entityManager,
                delegate: self
            )
        }
        return nil
    }()
        
    private let configuration = Configuration()
    
    private static let contentConfigurationCellIdentifier = "contentConfigurationCellIdentifier"
    
    // Keep track of debug info taps and configure threshold after how many taps to show debug info
    private let showDebugInfoThreshold = 5
    private var showDebugInfo: Bool {
        showDebugInfoTapCounter >= showDebugInfoThreshold || EnvironmentType.current == .xcode
    }
    
    // MARK: - Lifecycle
    
    init(
        for group: ThreemaFramework.Group,
        displayMode: GroupDetails.DisplayMode,
        groupDetailsViewController: GroupDetailsViewController,
        tableView: UITableView
    ) {
        self.group = group
        self.displayMode = displayMode
        self.groupDetailsViewController = groupDetailsViewController
        self.tableView = tableView

        let em = BusinessInjector.ui.entityManager
        self.conversation = em.entityFetcher.conversationEntity(
            for: group.groupIdentity, myIdentity: BusinessInjector.ui.myIdentityStore.identity
        )!

        super.init(tableView: tableView, cellProvider: cellProvider)
    }
    
    @available(*, unavailable)
    override init(
        tableView: UITableView,
        cellProvider: @escaping UITableViewDiffableDataSource<GroupDetails.Section, GroupDetails.Row>.CellProvider
    ) {
        fatalError("Just use init(...).")
    }
    
    func registerHeaderAndCells() {
        tableView?.registerHeaderFooter(DetailsSectionHeaderView.self)
        
        tableView?.registerCell(ContactCell.self)
        tableView?.registerCell(MembersActionDetailsTableViewCell.self)
        tableView?.registerCell(ActionDetailsTableViewCell.self)
        tableView?.registerCell(DoNotDisturbDetailsTableViewCell.self)
        tableView?.registerCell(SwitchDetailsTableViewCell.self)
        tableView?.registerCell(WallpaperTableViewCell.self)
        tableView?.register(
            UITableViewCell.self,
            forCellReuseIdentifier: GroupDetailsDataSource.contentConfigurationCellIdentifier
        )
    }
    
    private let cellProvider: GroupDetailsDataSource.CellProvider = { tableView, indexPath, row in
        
        var cell: UITableViewCell
        
        switch row {
        
        case .meContact:
            let contactCell: ContactCell = tableView.dequeueCell(for: indexPath)
            contactCell.size = .medium
            contactCell.content = .me
            cell = contactCell
        
        case let .contact(contact, isSelfMember: isSelfMember):
            let contactCell: ContactCell = tableView.dequeueCell(for: indexPath)
            contactCell.size = .medium
            contactCell.content = .contact(contact)
            contactCell.contentView.alpha = !isSelfMember ? Configuration.leftAlpha : 1
            cell = contactCell
            
        case .unknownContact:
            let contactCell: ContactCell = tableView.dequeueCell(for: indexPath)
            contactCell.size = .medium
            contactCell.content = .unknownContact
            cell = contactCell
            
        case let .membersAction(action):
            let actionCell: MembersActionDetailsTableViewCell = tableView.dequeueCell(for: indexPath)
            actionCell.action = action
            cell = actionCell
            
        case let .meCreator(left, inMembers: _):
            let contactCell: ContactCell = tableView.dequeueCell(for: indexPath)
            contactCell.size = .medium
            contactCell.content = .me
            contactCell.contentView.alpha = left ? Configuration.leftAlpha : 1
            cell = contactCell
            
        case let .contactCreator(contact, left: left, inMembers: _):
            let contactCell: ContactCell = tableView.dequeueCell(for: indexPath)
            contactCell.size = .medium
            contactCell.content = .contact(contact)
            contactCell.contentView.alpha = left ? Configuration.leftAlpha : 1
            cell = contactCell
            
        case .unknownContactCreator(_, inMembers: _):
            let contactCell: ContactCell = tableView.dequeueCell(for: indexPath)
            contactCell.size = .medium
            contactCell.content = .unknownContact
            // No alpha change as an unknown contact is always shown dimmed
            cell = contactCell
            
        case let .action(action):
            let actionCell: ActionDetailsTableViewCell = tableView.dequeueCell(for: indexPath)
            actionCell.action = action
            cell = actionCell
            
        case let .booleanAction(action):
            let switchCell: SwitchDetailsTableViewCell = tableView.dequeueCell(for: indexPath)
            switchCell.action = action
            cell = switchCell
        
        case let .doNotDisturb(action, group):
            let dndCell: DoNotDisturbDetailsTableViewCell = tableView.dequeueCell(for: indexPath)
            dndCell.action = action
            dndCell.type = .group(group)
            cell = dndCell
            
        case let .wallpaper(action, isDefault):
            let wallpaperCell: WallpaperTableViewCell = tableView.dequeueCell(for: indexPath)
            wallpaperCell.action = action
            wallpaperCell.isDefault = isDefault
            return wallpaperCell
            
        case let .fsDebugMember(contact: contact, sessionInfo: sessionInfo):
            let cell = tableView.dequeueReusableCell(
                withIdentifier: GroupDetailsDataSource.contentConfigurationCellIdentifier,
                for: indexPath
            )
            cell.selectionStyle = .none
            
            var contentConfiguration = UIListContentConfiguration.valueCell()
            contentConfiguration.text = contact.displayName
            contentConfiguration.secondaryText = sessionInfo
            
            cell.contentConfiguration = contentConfiguration
            return cell
        }
        
        return cell
    }
    
    // MARK: - Configure content
    
    func configureData() {
        var snapshot = NSDiffableDataSourceSnapshot<GroupDetails.Section, GroupDetails.Row>()
        
        // Only add a section if there are any rows to show
        func appendSectionIfNonEmptyItems(section: GroupDetails.Section, with items: [GroupDetails.Row]) {
            guard !items.isEmpty else {
                return
            }
            
            snapshot.appendSections([section])
            snapshot.appendItems(items)
        }
        
        snapshot.appendSections([.members])
        snapshot.appendItems(groupMembers())
        snapshot.appendSections([.creator])
        snapshot.appendItems([creatorRow()])
        snapshot.appendSections([.wallpaper])
        snapshot.appendItems(wallpaperActions)
        
        if displayMode == .conversation {
            appendSectionIfNonEmptyItems(section: .contentActions, with: contentActions)
        }
        
        snapshot.appendSections([.notifications])
        snapshot.appendItems(notificationRows)
        appendSectionIfNonEmptyItems(section: .groupActions, with: groupActions)
        appendSectionIfNonEmptyItems(section: .destructiveGroupActions, with: destructiveGroupActions)
        
        if showDebugInfo {
            snapshot.appendSections([.debugInfo])
            if let resetSpamDetectionState {
                snapshot.appendItems(resetSpamDetectionState)
            }
            snapshot.appendItems(fsDebugMembers)
        }
        
        apply(snapshot, animatingDifferences: false)
    }
    
    // MARK: - Update content
    
    /// Freshly load the all the row items in the provided sections (and remove the section if there are no rows to
    /// show)
    ///
    /// If the you just want to refresh the items call `refresh(sections:)`.
    ///
    /// - Parameter sections: Sections to reload
    func reload(sections: [GroupDetails.Section]) {
        var localSnapshot = snapshot()
        
        func update(section: GroupDetails.Section, with items: [GroupDetails.Row]) {
            if items.isEmpty {
                localSnapshot.deleteSections([section])
            }
            else {
                localSnapshot.appendItems(items, toSection: section)
            }
        }
        
        for section in sections {
            if localSnapshot.sectionIdentifiers.contains(section) {
                let existingItems = localSnapshot.itemIdentifiers(inSection: section)
                localSnapshot.deleteItems(existingItems)
            }
            else {
                localSnapshot.appendSections([section])
            }
            
            switch section {
            case .contentActions:
                update(section: .contentActions, with: contentActions)
            case .members:
                localSnapshot.appendItems(groupMembers(), toSection: .members)
                localSnapshot.reloadSections([.members])
            case .creator:
                localSnapshot.appendItems([creatorRow()], toSection: .creator)
            case .groupActions:
                update(section: .groupActions, with: groupActions)
            case .destructiveGroupActions:
                update(section: .destructiveGroupActions, with: destructiveGroupActions)
            case .wallpaper:
                localSnapshot.appendItems(wallpaperActions, toSection: .wallpaper)
            case .debugInfo:
                if showDebugInfo {
                    if let resetSpamDetectionState {
                        localSnapshot.appendItems(resetSpamDetectionState, toSection: .debugInfo)
                    }
                    localSnapshot.appendItems(fsDebugMembers, toSection: .debugInfo)
                }
                else {
                    update(section: .debugInfo, with: [])
                }
            default:
                fatalError("Unable to update section: \(section)")
            }
        }
        
        apply(localSnapshot)
    }
    
    /// Lightweight refresh of the provided sections
    /// - Parameter sections: Sections to refresh
    func refresh(sections: [GroupDetails.Section]) {
        var localSnapshot = snapshot()
        let sectionsExistingInSnapshot = sections.filter { localSnapshot.sectionIdentifiers.contains($0) }
        localSnapshot.reloadSections(sectionsExistingInSnapshot)
        apply(localSnapshot)
    }
}

// MARK: - Quick Actions

extension GroupDetailsDataSource {
    
    func quickActions(in viewController: UIViewController) -> [QuickAction] {
        switch displayMode {
        case .default:
            defaultQuickActions(in: viewController)
        case .conversation:
            conversationQuickActions(in: viewController)
        }
    }
    
    private func defaultQuickActions(in viewController: UIViewController) -> [QuickAction] {
        var actions = [QuickAction]()
        
        // Only show message button if we're in the group
        if group.isSelfMember {
            let messageQuickAction = QuickAction(
                imageName: "threema.lock.bubble.right.fill",
                title: #localize("message"),
                accessibilityIdentifier: "GroupDetailsDataSourceMessageQuickActionButton"
            ) { [weak self] _ in
                guard let strongSelf = self else {
                    return
                }
                
                NotificationCenter.default.post(
                    name: NSNotification.Name(rawValue: kNotificationShowConversation),
                    object: nil,
                    userInfo: [
                        kKeyConversation: strongSelf.conversation,
                        kKeyForceCompose: true,
                    ]
                )
            }
            
            actions.append(messageQuickAction)
        }
        actions.append(dndQuickAction(in: viewController))
        if let groupCallQuickAction = groupCallQuickAction(in: viewController) {
            actions.append(groupCallQuickAction)
        }
        
        return actions
    }
    
    private func conversationQuickActions(in viewController: UIViewController) -> [QuickAction] {
        var conversationDetailsQuickActions = [QuickAction]()
        
        conversationDetailsQuickActions.append(dndQuickAction(in: viewController))
        if !RemoteSecretProvider.isRemoteSecretEnabled,
           let searchChatQuickAction = searchChatQuickAction(in: viewController, for: conversation) {
            conversationDetailsQuickActions.append(searchChatQuickAction)
        }
        if let groupCallQuickAction = groupCallQuickAction(in: viewController) {
            conversationDetailsQuickActions.append(groupCallQuickAction)
        }
        
        return conversationDetailsQuickActions
    }
    
    private func dndQuickAction(in viewController: UIViewController) -> QuickAction {
        let dndImageNameProvider: QuickAction.ImageNameProvider = { [weak self] in
            guard let strongSelf = self else {
                return "bell.fill"
            }
            
            return strongSelf.group.pushSetting.sfSymbolNameForPushSetting
        }
        
        return QuickAction(
            imageNameProvider: dndImageNameProvider,
            title: #localize("doNotDisturb_title"),
            accessibilityIdentifier: "GroupDetailsDataSourceDndQuickActionButton"
        ) { [weak self, weak viewController] quickAction in
            guard let strongSelf = self,
                  let strongViewController = viewController
            else {
                return
            }
            
            let dndViewController = DoNotDisturbViewController(pushSetting: strongSelf.group.pushSetting) { _ in
                quickAction.reload()
                strongSelf.refresh(sections: [.notifications])
            }
            
            let dndNavigationController = ThemedNavigationController(rootViewController: dndViewController)
            dndNavigationController.modalPresentationStyle = .formSheet
            
            strongViewController.present(dndNavigationController, animated: true)
        }
    }
    
    private func searchChatQuickAction(
        in viewController: UIViewController,
        for conversation: ConversationEntity
    ) -> QuickAction? {
        let messageFetcher = MessageFetcher(for: conversation, with: businessInjector.entityManager)
        guard messageFetcher.count() > 0 else {
            return nil
        }
        
        guard let groupDetailsViewController = viewController as? GroupDetailsViewController else {
            return nil
        }
        
        let quickAction = QuickAction(
            imageName: "magnifyingglass",
            title: #localize("search"),
            accessibilityIdentifier: "GroupDetailsDataSourceSearchQuickActionButton"
        ) { [weak groupDetailsViewController] _ in
            groupDetailsViewController?.startChatSearch()
        }
        
        return quickAction
    }
    
    private func groupCallQuickAction(in viewController: UIViewController) -> QuickAction? {
        // Only show call icon if group calls are enabled and is not note group
        guard UserSettings.shared().enableThreemaGroupCalls, !group.isNoteGroup,
              group.isSelfMember else {
            return nil
        }
        
        // Can we synchronously test here if this contact supports calls (without updating the
        // feature mask) instead of checking when the action is actually triggered?
        let quickAction = QuickAction(
            imageName: "threema.phone.fill",
            title: #localize("group_call_title"),
            accessibilityIdentifier: "GroupDetailsDataSourceGroupCallQuickActionButton"
        ) { _ in
            CallProvider.shared.startGroupCall(in: self.group, intent: .createOrJoin)
        }
        
        return quickAction
    }
}

// MARK: - Media & Polls Quick Actions

extension GroupDetailsDataSource {
    
    var mediaStarredAndPollsQuickActions: [QuickAction] {
        var quickActions = [QuickAction]()
        
        guard let viewController = groupDetailsViewController else {
            return quickActions
        }
        
        guard displayMode == .conversation else {
            return quickActions
        }
        
        if hasMedia(for: conversation) {
            quickActions.append(mediaQuickAction(for: conversation, in: viewController))
        }
        
        if hasStarred(in: conversation) {
            quickActions.append(starredQuickAction())
        }
        
        businessInjector.entityManager.performAndWait {
            if self.businessInjector.entityManager.entityFetcher.ballotEntitiesCount(for: self.conversation) > 0 {
                quickActions.append(contentsOf: self.ballotsQuickAction(for: self.conversation, in: viewController))
            }
        }
        
        return quickActions
    }
    
    private func hasMedia(for conversation: ConversationEntity) -> Bool {
        businessInjector.entityManager.entityFetcher.mediaMessageCount(for: conversation) > 0
    }
    
    private func hasStarred(in conversation: ConversationEntity) -> Bool {
        businessInjector.entityManager.performAndWait {
            self.businessInjector.entityManager.entityFetcher.starredMessageCount(for: conversation) > 0
        }
    }
    
    private func mediaQuickAction(
        for conversation: ConversationEntity,
        in viewController: UIViewController
    ) -> QuickAction {
        let localizedMediaString = #localize("media_overview")
        
        let conversationID = conversation.objectID
        
        return QuickAction(
            imageName: "photo.fill.on.rectangle.fill",
            title: localizedMediaString,
            accessibilityIdentifier: "GroupDetailsDataSourceMediaQuickActionButton"
        ) { [weak self] _ in
            guard let self else {
                return
            }
            if businessInjector.userSettings.newMediaBrowserEnabled {
                guard let groupDetailsViewController else {
                    return
                }
                showMediaBrowser(for: conversationID, on: groupDetailsViewController)
            }
            else {
                guard let photoBrowser = self.photoBrowserWrapper else {
                    return
                }
                photoBrowser.openPhotoBrowser()
            }
        }
    }
    
    private func showMediaBrowser(for conversationID: NSManagedObjectID, on viewController: UIViewController) {
        guard mediaBrowserCoordinator == nil else {
            return
        }
        
        let coordinator = MediaBrowserCoordinator(
            conversationID: conversationID,
            entityManager: businessInjector.entityManager,
            willDeleteMessages: { [weak self] objectIDs in
                self?.willDeleteMessages(with: objectIDs)
            },
            onDismiss: { [weak self] in
                self?.mediaBrowserCoordinator = nil
            }
        )
        mediaBrowserCoordinator = coordinator
        coordinator.showGrid(on: viewController)
    }
    
    private func ballotsQuickAction(
        for conversation: ConversationEntity,
        in viewController: UIViewController
    ) -> [QuickAction] {
        let localizedBallotsString = #localize("ballots")
        
        return [QuickAction(
            imageName: "chart.pie.fill",
            title: localizedBallotsString,
            accessibilityIdentifier: "GroupDetailsDataSourceBallotQuickActionButton"
        ) { [weak self, weak conversation, weak viewController] _ in
            guard let self, let viewController,
                  let conversation else {
                return
            }
            
            let pollListController = UIHostingController(rootView: ListPollView(
                entityManager: businessInjector.entityManager,
                conversation: conversation, onDelete: { deletedMessagesObjectIDs in
                    self.willDeleteMessages(with: deletedMessagesObjectIDs)
                }
            ))

            viewController.present(pollListController, animated: true)
        }]
    }
    
    private func starredQuickAction() -> QuickAction {
        QuickAction(
            imageName: "star.fill",
            title: #localize("marker_details_title"),
            accessibilityIdentifier: #localize("marker_details_title")
        ) { [weak groupDetailsViewController] _ in
            groupDetailsViewController?.startChatSearch(forStarred: true)
        }
    }
}

// MARK: - Sections

extension GroupDetailsDataSource {
    
    func groupMembers(limited: Bool = true) -> [GroupDetails.Row] {
        var rows = [GroupDetails.Row]()
        let numberOfInlineMembers = configuration.maxNumberOfMembersShownInline
        
        // Add members
        var sortedMembers = ArraySlice(group.sortedMembers)

        if limited {
            sortedMembers = sortedMembers.prefix(numberOfInlineMembers)
        }
        
        let creator = group.creator
        rows.append(contentsOf: sortedMembers.map { member in
            // Use creator row for creator
            guard member != creator else {
                return creatorRow(inMembers: true)
            }

            switch member {
            case .me:
                return .meContact
            case let .contact(contact):
                return .contact(contact, isSelfMember: group.isSelfMember)
            case .unknown:
                return .unknownContact
            }
        })
        
        return rows
    }
    
    private func creatorRow(inMembers: Bool = false) -> GroupDetails.Row {
        let left = group.didCreatorLeave || !group.isSelfMember
        switch group.creator {
        case .me:
            return .meCreator(left: left, inMembers: inMembers)
        case let .contact(contact):
            return .contactCreator(contact, left: left, inMembers: inMembers)
        case .unknown:
            return .unknownContactCreator(left: left, inMembers: inMembers)
        }
    }
    
    private var contentActions: [GroupDetails.Row] {
        var rows = [GroupDetails.Row]()
        
        if ConversationExporter.canExport(conversation: conversation, entityManager: businessInjector.entityManager) {
            let localizedExportConversationTitle = #localize("export_chat")
            
            let exportConversationAction = Details.Action(
                title: localizedExportConversationTitle,
                imageName: "square.and.arrow.up"
            ) { [weak self] view in
                guard let self,
                      let groupDetailsViewController
                else {
                    return
                }
                
                let localizedTitle = #localize("include_media_title")
                let localizedMessage = #localize("include_media_message")
                let localizedIncludeMediaTitle = #localize("include_media")
                let localizedExcludeMediaTitle = #localize("without_media")
                
                func exportMediaAction(
                    includeMedia: Bool
                ) -> ((UIAlertAction) -> Void) {
                    { [weak self] _ in
                        guard let exporter = self?.conversationExporter else {
                            return
                        }
                        
                        exporter.updateWithMedia(to: includeMedia)
                        exporter.exportConversation(from: view)
                    }
                }
                
                UIAlertTemplate.showSheet(
                    owner: groupDetailsViewController,
                    popOverSource: view,
                    title: localizedTitle,
                    message: localizedMessage,
                    actions: [
                        UIAlertAction(
                            title: localizedIncludeMediaTitle,
                            style: .default,
                            handler: exportMediaAction(includeMedia: true)
                        ),
                        UIAlertAction(
                            title: localizedExcludeMediaTitle,
                            style: .default,
                            handler: exportMediaAction(includeMedia: false)
                        ),
                    ]
                )
            }
            rows.append(.action(exportConversationAction))
        }
        
        let messageFetcher = MessageFetcher(for: conversation, with: businessInjector.entityManager)
        if messageFetcher.count() > 0 {
            let localizedActionTitle = #localize("messages_delete_all_button")
            
            let deleteAllContentAction = Details.Action(
                title: localizedActionTitle,
                imageName: "trash",
                destructive: true
            ) { [weak self, weak groupDetailsViewController] _ in
                guard let strongSelf = self,
                      let strongGroupDetailsViewController = groupDetailsViewController
                else {
                    return
                }
                
                let localizedTitle = #localize("messages_delete_all_confirm_title")
                let localizedMessage = #localize("messages_delete_all_confirm_message")
                let localizedDelete = #localize("delete")
                
                UIAlertTemplate.showDestructiveAlert(
                    owner: strongGroupDetailsViewController,
                    title: localizedTitle,
                    message: localizedMessage,
                    titleDestructive: localizedDelete,
                    actionDestructive: { _ in
                        if let tableView = strongSelf.tableView {
                            RunLoop.main.schedule {
                                let hud = MBProgressHUD(view: tableView)
                                hud.minShowTime = 1.0
                                hud.label.text = #localize("delete_in_progress")
                                tableView.addSubview(hud)
                                hud.show(animated: true)
                            }
                        }
                        
                        strongGroupDetailsViewController.willDeleteAllMessages()
                        
                        strongSelf.businessInjector.entityManager.perform {
                            _ = strongSelf.businessInjector.entityManager.entityDestroyer
                                .deleteMessages(of: strongSelf.conversation)
                            strongSelf.reload(sections: [.contentActions])
                            
                            DispatchQueue.main.async {
                                if let tableView = strongSelf.tableView {
                                    MBProgressHUD.hide(for: tableView, animated: true)
                                }
                            }
                        }
                    }
                )
            }
            rows.append(.action(deleteAllContentAction))
        }
        
        return rows
    }
    
    private var notificationRows: [GroupDetails.Row] {
        var rows = [GroupDetails.Row]()
        
        let localizedDoNotDisturbTitle = #localize("doNotDisturb_title")
        let doNotDisturbAction = Details
            .Action(title: localizedDoNotDisturbTitle) { [weak self, weak groupDetailsViewController] _ in
                guard let strongSelf = self,
                      let strongGroupDetailsViewController = groupDetailsViewController
                else {
                    return
                }
                
                let dndViewController = DoNotDisturbViewController(
                    pushSetting: strongSelf.group.pushSetting,
                    willDismiss: { [weak self, weak groupDetailsViewController] _ in
                        self?.refresh(sections: [.notifications])
                        groupDetailsViewController?.reloadHeader()
                    }
                )
                
                let dndNavigationController = ThemedNavigationController(rootViewController: dndViewController)
                dndNavigationController.modalPresentationStyle = .formSheet
                
                strongGroupDetailsViewController.present(dndNavigationController, animated: true)
            }
        rows.append(.doNotDisturb(action: doNotDisturbAction, group: group))
        
        let localizedPlayNotificationSoundTitle = #localize("notification_sound_title")
        let playSoundBooleanAction = Details.BooleanAction(
            title: localizedPlayNotificationSoundTitle,
            boolProvider: { [weak self] () -> Bool in
                guard let strongSelf = self else {
                    return true
                }
            
                return !strongSelf.group.pushSetting.muted
            }
        ) { [weak self, weak groupDetailsViewController] isSet in
            Task { @MainActor in
                guard let strongSelf = self else {
                    return
                }

                var pushSetting = strongSelf.group.pushSetting
                pushSetting.muted = !isSet
                await strongSelf.businessInjector.pushSettingManager.save(pushSetting: pushSetting, sync: true)
                groupDetailsViewController?.reloadHeader()
            }
        }
        rows.append(.booleanAction(playSoundBooleanAction))
        
        return rows
    }
    
    private var groupActions: [GroupDetails.Row] {
        var rows = [GroupDetails.Row]()
        
        // Allow group sync if I'm the creator
        if group.isOwnGroup {
            let localizedSynchronizeGroupTitle = #localize("group_sync_button")
            let synchronizeGroupAction = Details.Action(
                title: localizedSynchronizeGroupTitle,
                imageName: "arrow.triangle.2.circlepath"
            ) { [weak self] _ in
                guard let strongSelf = self else {
                    return
                }

                Task { @MainActor in
                    do {
                        try await strongSelf.businessInjector.groupManager.sync(group: strongSelf.group)
                        NotificationPresenterWrapper.shared.present(type: .groupSyncSuccess)
                    }
                    catch {
                        DDLogError("Sync of group failed: \(error)")
                        NotificationPresenterWrapper.shared.present(type: .groupSyncError)
                    }
                }
            }
            rows.append(.action(synchronizeGroupAction))
        }
        
        // Only allow cloning if not disabled by mdm
        if let mdmSetup, !mdmSetup.disableCreateGroup() {
            let localizedCloneGroupTitle = #localize("group_clone_button")
            let cloneGroupAction = Details.Action(
                title: localizedCloneGroupTitle,
                imageName: "doc.on.doc"
            ) { [weak self, weak groupDetailsViewController] _ in
                guard let strongSelf = self,
                      let strongGroupDetailsViewController = groupDetailsViewController
                else {
                    return
                }
                
                // Safety net if creating new groups got disabled in the meantime
                guard let mdmSetup = strongSelf.mdmSetup, !mdmSetup.disableCreateGroup() else {
                    let localizedDisabledByDevicePolicy = #localize("disabled_by_device_policy")
                    UIAlertTemplate.showOKAlert(
                        owner: strongGroupDetailsViewController,
                        title: localizedDisabledByDevicePolicy,
                        message: nil
                    )
                    return
                }
                
                // Confirm cloning
                
                let localizedGroupCloneTitle = #localize("group_clone_title")
                let localizedGroupCloneMessage = #localize("group_clone_message")
                let localizedGroupCloneActionButton = #localize("group_clone_action_button")
                
                UIAlertTemplate.showAlert(
                    owner: strongGroupDetailsViewController,
                    title: localizedGroupCloneTitle,
                    message: localizedGroupCloneMessage,
                    titleOk: localizedGroupCloneActionButton,
                    actionOk: { [weak self] _ in
                        guard let self else {
                            return
                        }
                        
                        let onSaveDisplayMode: OnSaveDisplayMode =
                            if displayMode == .default {
                                .showDetails
                            }
                            else {
                                .showChat
                            }
                        let cloneGroupVC = SelectContactListViewController(
                            contentSelectionMode: .group(.clone(original: strongSelf.group)),
                            onSaveDisplayMode: onSaveDisplayMode
                        )
                        let navC = UINavigationController(rootViewController: cloneGroupVC)
                        strongGroupDetailsViewController.present(navC, animated: true)
                    }
                )
            }
            rows.append(.action(cloneGroupAction))
        }
        
        return rows
    }
    
    private var destructiveGroupActions: [GroupDetails.Row] {
        var rows = [GroupDetails.Row]()
        
        if group.canLeave {
            let localizedGroupTitle = #localize("group_leave_button")
            let leaveAction = Details.Action(
                title: localizedGroupTitle,
                destructive: true
            ) { [weak self, weak groupDetailsViewController] _ in
                guard let strongSelf = self,
                      let strongGroupDetailsViewController = groupDetailsViewController
                else {
                    return
                }
                
                var cell: UITableViewCell?
                if let indexPathForSelectedRow = strongSelf.tableView?.indexPathForSelectedRow {
                    cell = strongSelf.tableView?.cellForRow(at: indexPathForSelectedRow)
                }

                DeleteConversationAction.execute(
                    for: strongSelf.group.conversation,
                    owner: strongGroupDetailsViewController,
                    anchorView: cell ?? strongGroupDetailsViewController.view,
                    singleFunction: .leaveDissolve
                ) { _ in
                    DDLogVerbose("Left group")
                }
            }
            rows.append(.action(leaveAction))
        }
        else if group.canDissolve {
            let localizedGroupTitle = #localize("group_dissolve_button")
            let dissolveAction = Details.Action(
                title: localizedGroupTitle,
                destructive: true
            ) { [weak self, weak groupDetailsViewController] _ in
                guard let strongSelf = self,
                      let strongGroupDetailsViewController = groupDetailsViewController
                else {
                    return
                }
                
                var cell: UITableViewCell?
                if let indexPathForSelectedRow = strongSelf.tableView?.indexPathForSelectedRow {
                    cell = strongSelf.tableView?.cellForRow(at: indexPathForSelectedRow)
                }

                DeleteConversationAction.execute(
                    for: strongSelf.group.conversation,
                    owner: strongGroupDetailsViewController,
                    anchorView: cell ?? strongGroupDetailsViewController.view,
                    singleFunction: .leaveDissolve
                ) { _ in
                    DDLogVerbose("Group was deleted")
                }
            }
            rows.append(.action(dissolveAction))
        }
        
        let localizedGroupTitle = #localize("group_delete")
        let deleteAction = Details.Action(
            title: localizedGroupTitle,
            destructive: true
        ) { [weak self, weak groupDetailsViewController] _ in
            guard let strongSelf = self,
                  let strongGroupDetailsViewController = groupDetailsViewController
            else {
                return
            }
            
            var cell: UITableViewCell?
            if let indexPathForSelectedRow = strongSelf.tableView?.indexPathForSelectedRow {
                cell = strongSelf.tableView?.cellForRow(at: indexPathForSelectedRow)
            }
                        
            DeleteConversationAction.execute(
                for: strongSelf.group.conversation,
                owner: strongGroupDetailsViewController,
                anchorView: cell ?? strongGroupDetailsViewController.view,
                singleFunction: .delete
            ) { _ in
                DDLogVerbose("Group was deleted")
            }
        }
        rows.append(.action(deleteAction))
        
        return rows
    }
    
    private var wallpaperActions: [GroupDetails.Row] {
        var row = [GroupDetails.Row]()
        
        let wallpaperAction = Details.Action(
            title: #localize("settings_chat_wallpaper_title")
        ) { [weak self] _ in
            guard let strongSelf = self else {
                return
            }
            
            let navigationController = CustomWallpaperSelectionViewController()
                .customWallpaperSelectionView(conversationID: strongSelf.conversation.objectID) {
                    strongSelf.reload(sections: [.wallpaper])
                }
                
            navigationController.modalPresentationStyle = .formSheet
            strongSelf.groupDetailsViewController?.present(navigationController, animated: true)
        }
        
        let settingsStore = businessInjector.settingsStore
        row.append(.wallpaper(
            action: wallpaperAction,
            isDefault: !settingsStore.wallpaperStore.hasCustomWallpaper(for: conversation.objectID)
        ))
        return row
    }
    
    // MARK: Debug info
    
    private var fsDebugMembers: [GroupDetails.Row] {
        var rows = [GroupDetails.Row]()

        for member in group.members {
            let session = try? businessInjector.dhSessionStore.bestDHSession(
                myIdentity: businessInjector.myIdentityStore.identity,
                peerIdentity: member.identity.rawValue
            )
            
            rows.append(
                .fsDebugMember(
                    contact: member,
                    sessionInfo: session?.description ?? "No Session"
                )
            )
        }
        
        return rows
    }

    private var resetSpamDetectionState: [GroupDetails.Row]? {
        guard displayMode == .conversation else {
            return nil
        }
        let conversationObjectID = conversation.objectID

        let resetAction = Details.Action(
            title: "Reset Spam Detection State",
            destructive: true
        ) { [weak self] _ in
            guard let self else {
                return
            }

            self.businessInjector.entityManager.performAndWaitSave { [weak self] in
                let entityFetcher = self?.businessInjector.entityManager.entityFetcher
                let conversationEntity = entityFetcher?.conversationEntity(
                    with: conversationObjectID
                )
                conversationEntity?.spamReportingState = .open
            }
        }

        return [.action(resetAction)]
    }
}

// MARK: - Public members header configuration

extension GroupDetailsDataSource {
    var membersTitleSummary: String {
        group.membersTitleSummary
    }
    
    // This might be off by one compared to the number of contacts shown in the list as the creator
    // is always shown. Also when they left the group.
    var numberOfMembers: Int {
        group.numberOfMembers
    }
    
    var hasMoreMembersToShow: Bool {
        var numberOfGroupMembersWithCreator = group.numberOfMembers
        
        // Workaround as the creator is always shown in the members list (also when they left the
        // group). This is for consistency with the group `membersList` shown in `GroupCell`.
        if group.didCreatorLeave {
            numberOfGroupMembersWithCreator += 1
        }
        
        return numberOfGroupMembersWithCreator > configuration.maxNumberOfMembersShownInline
    }
    
    func showAllMembers(in viewController: UIViewController) {
        let groupMembersTableViewController = GroupMembersTableViewController(groupDetailsDataSource: self)
        
        viewController.show(groupMembersTableViewController, sender: viewController)
    }
}

// MARK: - MWPhotoBrowserWrapperDelegate

extension GroupDetailsDataSource: MWPhotoBrowserWrapperDelegate {
    func willDeleteMessages(with objectIDs: [NSManagedObjectID]) {
        groupDetailsViewController?.willDeleteMessages(with: objectIDs)
    }
}
