import CocoaLumberjackSwift
import Foundation
import GroupCalls
import ThreemaFramework
import ThreemaMacros
import UIKit

/// Active or archived conversation list, depending on `ConversationListConfiguration`
final class ConversationListViewController: UIViewController {

    // MARK: - Properties

    private let configuration: ConversationListConfiguration
    private let businessInjector: any BusinessInjectorProtocol
    private let appFlavorService: any AppFlavorServiceProtocol
    private let messageDraftStore: any MessageDraftStoreProtocol
    private let globalGroupCallManager: GlobalGroupCallManagerSingleton
    private let isRegularSizeClass: () -> Bool
    private let isAppInBackground: () -> Bool
    private let startGroupCall: (Group, GroupCallUserIntent) -> Void
    private weak var actionDelegate: (any ConversationListActionDelegate)?
    private weak var delegate: (any ConversationListViewControllerDelegate)?

    private lazy var provider = ConversationListProvider(
        archived: configuration.archived,
        hidePrivateChats: configuration.hidePrivateChats,
        entityManager: businessInjector.entityManager,
        userSettings: businessInjector.userSettings
    )
    
    private lazy var collectionView: UICollectionView = {
        let layout = ConversationListLayout.make(
            ConversationListLayout.SwipeActionsProviders(
                leading: { [weak self] conversation in
                    self?.makeLeadingSwipeActions(for: conversation)
                },
                trailing: { [weak self] conversation in
                    self?.makeTrailingSwipeActions(for: conversation)
                },
                conversationForIndexPath: { [weak self] indexPath in
                    self?.conversation(for: indexPath)
                }
            ),
            showsFooter: !configuration.archived
        )
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.translatesAutoresizingMaskIntoConstraints = false
        cv.backgroundColor = .clear
        cv.delegate = self
        cv.allowsMultipleSelectionDuringEditing = true
        return cv
    }()
    
    private lazy var cellRegistration = UICollectionView.CellRegistration<
        ConversationListCell, NSManagedObjectID
    > { [weak self] cell, _, id in
        guard let self, let conversation = self.provider.conversation(for: id) else {
            return
        }
        var config = self.businessInjector.entityManager.performAndWait {
            ConversationCellContentMapper.make(
                from: conversation,
                businessInjector: self.businessInjector,
                messageDraftStore: self.messageDraftStore,
                groupCall: self.dataSource.groupCallState(for: id)
            )
        }
        config.onGroupCallTap = { [weak self] in
            self?.groupCallTriggered(forItemWith: id)
        }
        cell.conversationConfiguration = config
        cell.onSwipeStateChange = { [weak self] cell, isSwiped in
            self?.swipeStateChanged(of: cell, isSwiped: isSwiped)
        }
    }
    
    private lazy var dataSource: ConversationListDiffableDataSource = ConversationListDiffableDataSource(
        collectionView: collectionView,
        provider: provider,
        businessInjector: businessInjector,
        globalGroupCallManager: globalGroupCallManager,
        isAppInBackground: isAppInBackground,
        cellRegistration: cellRegistration
    )
    
    private lazy var bottomToolbar: UIToolbar = {
        let toolbar = UIToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.isHidden = true
        return toolbar
    }()
    
    private lazy var workStatusBanner: ConversationListWorkStatusBannerView? = {
        guard appFlavorService.isWork, !configuration.archived else {
            return nil
        }
        
        let status = businessInjector.workAvailabilityStatusManager.ownStatus()
        let banner = ConversationListWorkStatusBannerView(status: status) { [weak self] in
            self?.changeOwnWorkAvailabilityStatus()
        }
        return banner
    }()
    
    private lazy var editButton: UIBarButtonItem = currentEditButton()
    
    private lazy var cancelButton = UIBarButtonItem.cancelButton(
        target: self,
        selector: #selector(hideToolbar)
    )

    private lazy var selectAllButton = UIBarButtonItem(
        title: #localize("select_all"),
        style: .plain,
        target: self,
        action: #selector(selectAllItems)
    )

    private lazy var newMessageButton: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            style: .plain,
            target: self,
            action: #selector(newMessage)
        )
        item.accessibilityLabel = #localize("new_message_accessibility")
        return item
    }()

    private(set) lazy var selectionManager = ConversationCollectionViewSelectionManager(
        collectionView: collectionView,
        indexPathForItem: { [weak self] (id: NSManagedObjectID) -> IndexPath? in
            self?.dataSource.indexPath(for: id)
        },
        isRegularSizeClass: { [weak self] in
            self?.isRegularSizeClass() == true
        },
        clearsSelectionOnViewWillAppear: { [weak self] (value: Bool) in
            self?.clearsSelectionOnViewWillAppear = value
        }
    )

    var selectedConversation: ConversationEntity? {
        selectionManager.selectedConversation
    }

    private lazy var hasArchivedChats: Bool = {
        let em = businessInjector.entityManager
        let count = em.performAndWait {
            em.entityFetcher.archivedConversationEntitiesCount()
        }
        return count > 0
    }()

    private var allSelected = false
    private var didStartMultiselect = false
    private var swipedCells = Set<ObjectIdentifier>()
    /// Prevents closing an empty list that never had any content
    private var hasHadContent = false
    private var clearsSelectionOnViewWillAppear = false
    private var didApplyReduceTransparencyLayoutFix = false

    private lazy var unreadCountBackButtonProvider = UnreadCountBackButtonProvider(
        displayScale: { [weak self] in
            self?.view.traitCollection.displayScale ?? 1
        }
    )
    /// Last unread count passed to `setBackButton(unread:)`, used to re-render the back button image
    private var backButtonUnreadCount: Int?
    private lazy var notificationManager = NotificationManager(businessInjector: businessInjector)
    private var unreadMessagesCountUpdate: DispatchWorkItem?
    /// Height reserved above the list content for the work status banner
    private var bannerHeight: CGFloat = 0
    private var bannerLayoutWidth: CGFloat = 0
    /// Block-based observers are not removed by `removeObserver(self)`
    private var blockObservers = [any NSObjectProtocol]()

    private lazy var archivedChatsButton: UIButton = {
        var configuration = UIButton.Configuration.plain()
        configuration.title = #localize("archived_chats")
        configuration.image = UIImage(systemName: "chevron.forward")
        configuration.imagePlacement = .trailing
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        configuration.buttonSize = .large

        let action = UIAction { [weak self] _ in
            self?.archivedChatsButtonTapped()
        }

        return UIButton(configuration: configuration, primaryAction: action)
    }()

    private lazy var archivedButtonCollapseConstraint = archivedChatsButton.heightAnchor
        .constraint(equalToConstant: 0)

    private lazy var archivedFooterRegistration = UICollectionView
        .SupplementaryRegistration<UICollectionReusableView>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] footerView, _, _ in
            guard let self, archivedChatsButton.superview !== footerView else {
                return
            }
            archivedChatsButton.removeFromSuperview()
            archivedChatsButton.translatesAutoresizingMaskIntoConstraints = false
            footerView.addSubview(archivedChatsButton)
            NSLayoutConstraint.activate([
                archivedChatsButton.topAnchor.constraint(equalTo: footerView.topAnchor),
                archivedChatsButton.leadingAnchor.constraint(equalTo: footerView.leadingAnchor),
                archivedChatsButton.trailingAnchor.constraint(equalTo: footerView.trailingAnchor),
                archivedChatsButton.bottomAnchor.constraint(equalTo: footerView.bottomAnchor),
            ])
        }

    private lazy var globalSearchResultsViewController = GlobalSearchResultsViewController(
        entityManager: businessInjector.entityManager,
        userSettings: businessInjector.userSettings,
        settingsStore: businessInjector.settingsStore,
        selectionDelegate: delegate
    )

    private lazy var searchController: UISearchController = {
        var controller = UISearchController(searchResultsController: globalSearchResultsViewController)
        controller.searchResultsUpdater = globalSearchResultsViewController
        controller.delegate = globalSearchResultsViewController
        controller.obscuresBackgroundDuringPresentation = false

        controller.searchBar.placeholder = #localize("conversations_global_search_placeholder")
        controller.searchBar.scopeButtonTitles = globalSearchResultsViewController.searchScopeButtonTitles
        controller.searchBar.searchTextField.allowsCopyingTokens = false

        return controller
    }()

    // MARK: - Lifecycle

    init(
        configuration: ConversationListConfiguration,
        businessInjector: any BusinessInjectorProtocol,
        appFlavorService: any AppFlavorServiceProtocol,
        messageDraftStore: any MessageDraftStoreProtocol,
        globalGroupCallManager: GlobalGroupCallManagerSingleton,
        isRegularSizeClass: @escaping () -> Bool,
        isAppInBackground: @escaping () -> Bool,
        startGroupCall: @escaping (Group, GroupCallUserIntent) -> Void,
        actionDelegate: any ConversationListActionDelegate,
        delegate: (any ConversationListViewControllerDelegate)? = nil
    ) {
        self.configuration = configuration
        self.businessInjector = businessInjector
        self.appFlavorService = appFlavorService
        self.messageDraftStore = messageDraftStore
        self.globalGroupCallManager = globalGroupCallManager
        self.isRegularSizeClass = isRegularSizeClass
        self.isAppInBackground = isAppInBackground
        self.startGroupCall = startGroupCall
        self.actionDelegate = actionDelegate
        self.delegate = delegate
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        blockObservers.forEach(NotificationCenter.default.removeObserver(_:))
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        setUpNavigationBar()
        setUpViews()
        setUpDataSource()

        updateHeaderIfNeeded()

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: Self, _) in
            self?.collectionView.performBatchUpdates(nil)
        }

        registerForTraitChanges([
            UITraitVerticalSizeClass.self,
            UITraitHorizontalSizeClass.self,
        ]) { (self: Self, _) in
            guard let unread = self.backButtonUnreadCount else {
                return
            }
            self.setBackButton(unread: unread)
        }

        addNotificationObservers()

        if !configuration.archived {
            globalSearchResultsViewController.setSearchController(searchController)
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if !configuration.archived,
           !isEditing,
           navigationItem.searchController == nil,
           !RemoteSecretProvider.isRemoteSecretEnabled {
            navigationItem.searchController = searchController
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        if !configuration.archived, UIAccessibility.isReduceTransparencyEnabled, !didApplyReduceTransparencyLayoutFix {
            didApplyReduceTransparencyLayoutFix = true
            UIView.performWithoutAnimation {
                self.searchController.isActive = true
                self.searchController.isActive = false
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateToolbarContentInset()

        if collectionView.bounds.width != bannerLayoutWidth {
            bannerLayoutWidth = collectionView.bounds.width
            layoutWorkStatusBanner()
        }
    }

    /// Keeps the toolbar clear of the floating tab bar
    private static var toolbarBottomSpacing: CGFloat {
        if #available(iOS 26.0, *) {
            8
        }
        else {
            0
        }
    }

    /// The toolbar sits on the safe area, so the list only needs to scroll its content clear of the toolbar itself
    private func updateToolbarContentInset() {
        var inset: CGFloat = 0
        if !bottomToolbar.isHidden {
            inset = bottomToolbar.bounds.height + 2 * Self.toolbarBottomSpacing
        }

        guard collectionView.contentInset.bottom != inset else {
            return
        }
        collectionView.contentInset.bottom = inset
        collectionView.verticalScrollIndicatorInsets.bottom = inset
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        selectionManager.handleViewWillAppear()
        if clearsSelectionOnViewWillAppear {
            deselectSelectedItems(animated: animated)
        }
        delegate?.willAppear()
        // The draft of the conversation that was just left might have changed without the row being visible
        if let selectedConversation {
            dataSource.reconfigureItems([selectedConversation.objectID])
        }
        definesPresentationContext = true
        updateNavigationBarContent()
        updateArchivedButton()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hideToolbar()
        definesPresentationContext = false
        delegate?.willDisappear()
    }

    override var canBecomeFirstResponder: Bool { true }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(newMessage) {
            return !configuration.archived
        }
        return super.canPerformAction(action, withSender: sender)
    }

    // MARK: - View setup

    private var listTitle: String {
        configuration.archived
            ? #localize("archived_title")
            : #localize("chats_title")
    }

    private func setUpNavigationBar() {
        title = listTitle

        navigationController?.navigationBar.prefersLargeTitles = true
        navigationItem.largeTitleDisplayMode = configuration.archived ? .never : .automatic

        updateNavigationBarButtons()
    }

    private func setUpViews() {
        view.backgroundColor = .systemBackground

        view.addSubview(collectionView)
        view.addSubview(bottomToolbar)

        // Inside the list like a table header: it scrolls with the rows, also when there are none
        if let banner = workStatusBanner {
            collectionView.addSubview(banner)
        }

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            bottomToolbar.leadingAnchor.constraint(equalTo: collectionView.frameLayoutGuide.leadingAnchor),
            bottomToolbar.trailingAnchor.constraint(equalTo: collectionView.frameLayoutGuide.trailingAnchor),
            bottomToolbar.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                constant: -Self.toolbarBottomSpacing
            ),
        ])
    }

    private func setUpDataSource() {
        if !configuration.archived {
            // Registrations must not be created inside the supplementary view provider
            let footerRegistration = archivedFooterRegistration
            dataSource.supplementaryViewProvider = { [weak self] _, _, indexPath in
                guard let self else {
                    return nil
                }
                return collectionView.dequeueConfiguredReusableSupplementary(
                    using: footerRegistration,
                    for: indexPath
                )
            }
        }

        dataSource.didApplySnapshot = { [weak self] count in
            self?.didApplySnapshot(count)
        }

        dataSource.start()
    }

    // MARK: - Snapshot completion

    private func didApplySnapshot(_ count: Int) {
        if count > 0 {
            hasHadContent = true
        }

        if configuration.emptyBehavior == .closeWhenEmpty, count == 0, hasHadContent {
            delegate?.listBecameEmpty()
        }

        updateArchivedButton()
    }

    // MARK: - Selection sync

    func setSelection(for conversation: ConversationEntity?) {
        selectionManager.setSelection(for: conversation)
    }

    func removeSelectedConversation() {
        selectionManager.removeSelection()
    }

    /// Restores the selection if an interactive pop back to the list is cancelled
    private func deselectSelectedItems(animated: Bool) {
        guard let selectedIndexPaths = collectionView.indexPathsForSelectedItems, !selectedIndexPaths.isEmpty else {
            return
        }

        guard animated, let transitionCoordinator else {
            selectedIndexPaths.forEach { collectionView.deselectItem(at: $0, animated: animated) }
            return
        }

        _ = transitionCoordinator.animate(
            alongsideTransition: { [weak self] _ in
                selectedIndexPaths.forEach { self?.collectionView.deselectItem(at: $0, animated: true) }
            },
            completion: { [weak self] context in
                guard context.isCancelled else {
                    return
                }
                for selectedIndexPath in selectedIndexPaths {
                    self?.collectionView.selectItem(at: selectedIndexPath, animated: false, scrollPosition: [])
                }
            }
        )
    }

    // MARK: - Navigation

    @objc private func newMessage() {
        delegate?.modalTriggered(.newChat)
    }

    private func archivedChatsButtonTapped() {
        actionDelegate?.archivedChatsTriggered()

        if isRegularSizeClass() {
            selectionManager.allowSelectionSetting = false
            clearsSelectionOnViewWillAppear = true
        }
    }

    // MARK: - Toolbar

    @objc private func showToolbar() {
        dataSource.isApplicationPaused = true

        if #available(iOS 26.0, *) {
            cancelButton.style = .plain
        }
        else {
            cancelButton.style = .done
        }

        setEditing(true, animated: true)
        collectionView.isEditing = true
        navigationItem.searchController = nil

        updateToolbarButtonTitles()
        setToolbarItems()
        bottomToolbar.isHidden = false
        view.setNeedsLayout()

        archivedChatsButton.isHidden = true
        archivedButtonCollapseConstraint.isActive = true
        collectionView.collectionViewLayout.invalidateLayout()
    }

    @objc private func hideToolbar() {
        setEditing(false, animated: true)
        collectionView.isEditing = false
        allSelected = false
        navigationItem.title = listTitle
        bottomToolbar.isHidden = true
        view.setNeedsLayout()

        if !configuration.archived, !RemoteSecretProvider.isRemoteSecretEnabled {
            navigationItem.searchController = searchController
        }

        DispatchQueue.main.async { [weak self] in
            self?.provider.performFetch()
            self?.selectionManager.selectItemIfNeeded()
        }
        dataSource.isApplicationPaused = false

        updateArchivedButton()
    }

    @objc private func selectAllItems() {
        if allSelected {
            for id in dataSource.snapshot().itemIdentifiers {
                if let indexPath = dataSource.indexPath(for: id) {
                    collectionView.deselectItem(at: indexPath, animated: false)
                }
            }
            allSelected = false
        }
        else {
            for id in dataSource.snapshot().itemIdentifiers {
                if let indexPath = dataSource.indexPath(for: id) {
                    collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
                }
            }
            allSelected = true
        }
        updateToolbarButtonTitles()
        setToolbarItems()
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        updateNavigationBarButtons()
        updateNavigationBarContent()
    }

    private func updateToolbarButtonTitles() {
        guard isEditing else {
            return
        }

        let selectedItems = collectionView.indexPathsForSelectedItems ?? []
        let selectedCount = selectedItems.count
        let totalCount = dataSource.snapshot().itemIdentifiers.count

        if selectedCount == totalCount {
            allSelected = true
            navigationItem.leftBarButtonItem?.title = #localize("deselect_all")
            navigationItem.title = #localize("all_selected")
        }
        else if selectedCount != 0 {
            allSelected = false
            navigationItem.leftBarButtonItem?.title = #localize("select_all")
            navigationItem.title = String.localizedStringWithFormat(
                #localize("selected_count"),
                selectedCount
            )
        }
        else {
            allSelected = false
            navigationItem.leftBarButtonItem?.title = #localize("select_all")
            navigationItem.title = listTitle
        }
    }

    private func setToolbarItems() {
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)

        if configuration.archived {
            let unarchiveButton = UIBarButtonItem(
                title: #localize("unarchive"),
                style: .plain,
                target: self,
                action: #selector(unarchiveSelected)
            )
            unarchiveButton.isEnabled = !(collectionView.indexPathsForSelectedItems ?? []).isEmpty
            bottomToolbar.items = [flexSpace, unarchiveButton]
        }
        else {
            let selected = collectionView.indexPathsForSelectedItems ?? []
            let hasUnread = selected.contains { indexPath in
                guard let conversation = conversation(for: indexPath) else {
                    return false
                }
                return conversation.unreadMessageCount != 0
            }

            // Without a selection the button is disabled and keeps its default title
            let readButtonTitle: String =
                if hasUnread || selected.isEmpty {
                    #localize("mark_read")
                }
                else {
                    #localize("mark_unread")
                }

            let readButton = UIBarButtonItem(
                title: readButtonTitle,
                style: .plain,
                target: self,
                action: #selector(readSelected)
            )
            let archiveButton = UIBarButtonItem(
                title: #localize("archive"),
                style: .plain,
                target: self,
                action: #selector(archiveSelected)
            )

            let hasSelection = !selected.isEmpty
            readButton.isEnabled = hasSelection
            archiveButton.isEnabled = hasSelection

            bottomToolbar.items = [readButton, flexSpace, archiveButton]
        }
    }

    private func updateNavigationBarButtons() {
        if isEditing {
            navigationItem.leftBarButtonItems = [selectAllButton]
            navigationItem.rightBarButtonItem = cancelButton
            return
        }

        if configuration.archived {
            navigationItem.leftBarButtonItems = nil
            navigationItem.rightBarButtonItem = editButton
        }
        else {
            navigationItem.leftBarButtonItem = editButton
            navigationItem.rightBarButtonItem = newMessageButton
        }
    }

    private func updateNavigationBarContent() {
        guard let navigationController = navigationController as? StatusNavigationController else {
            return
        }
        navigationController.updateNavigationBarContent()
    }
    
    private func currentEditButton() -> UIBarButtonItem {
        if configuration.archived {
            return UIBarButtonItem.editButton(target: self, selector: #selector(showToolbar))
        }

        let imageName: String =
            if #available(iOS 26.0, *) {
                "ellipsis"
            }
            else {
                "ellipsis.circle"
            }
        let item = UIBarButtonItem(
            title: #localize("edit"),
            image: UIImage(systemName: imageName),
            primaryAction: nil,
            menu: currentEditMenu()
        )
        item.accessibilityLabel = #localize("edit")
        return item
    }
    
    private func currentEditMenu() -> UIMenu {
        var children = [UIAction]()
        
        // Mark all as read
        children.append(
            UIAction(
                title: #localize("conversations_menu_read_all"),
                image: UIImage(systemName: "eye")
            ) { [weak self] _ in
                self?.actionDelegate?.readAllTriggered()
            }
        )
        
        // Archived chats
        if hasArchivedChats {
            children.append(
                UIAction(
                    title: #localize("archived_chats"),
                    image: UIImage(systemName: "archivebox")
                ) { [weak self] _ in
                    self?.archivedChatsButtonTapped()
                }
            )
        }
        
        // Select...
        children.append(UIAction(
            title: #localize("conversations_menu_select"),
            image: UIImage(systemName: "checkmark.circle")
        ) { [weak self] _ in
            self?.showToolbar()
        })
        
        return UIMenu(title: "", image: nil, identifier: nil, options: [], children: children)
    }

    // MARK: - Toolbar actions

    @objc private func readSelected() {
        guard let actionDelegate,
              let selectedItems = collectionView.indexPathsForSelectedItems else {
            return
        }
        let conversations = selectedItems.compactMap { conversation(for: $0) }
        actionDelegate.toolbarReadTapped(selectedConversations: conversations)
        hideToolbar()
    }

    @objc private func archiveSelected() {
        guard let actionDelegate,
              let selectedItems = collectionView.indexPathsForSelectedItems else {
            return
        }
        let conversations = selectedItems.compactMap { conversation(for: $0) }
        actionDelegate.toolbarArchiveTapped(selectedConversations: conversations)
        hideToolbar()
    }

    @objc private func unarchiveSelected() {
        guard let actionDelegate,
              let selectedItems = collectionView.indexPathsForSelectedItems else {
            return
        }
        let conversations = selectedItems.compactMap { conversation(for: $0) }
        actionDelegate.toolbarUnarchiveTapped(selectedConversations: conversations)
        hideToolbar()
    }

    // MARK: - Swipe actions

    /// Snapshots are held back while swipe actions are revealed: applying one resets the swiped row without animation
    private func swipeStateChanged(of cell: ConversationListCell, isSwiped: Bool) {
        if isSwiped {
            swipedCells.insert(ObjectIdentifier(cell))
        }
        else {
            swipedCells.remove(ObjectIdentifier(cell))
        }

        editButton.isEnabled = swipedCells.isEmpty

        guard !isEditing else {
            return
        }

        guard swipedCells.isEmpty else {
            dataSource.isApplicationPaused = true
            return
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, swipedCells.isEmpty, !isEditing else {
                return
            }
            dataSource.isApplicationPaused = false
            selectionManager.selectItemIfNeeded()
        }
    }

    private func makeLeadingSwipeActions(for conversation: ConversationEntity) -> UISwipeActionsConfiguration? {
        actionDelegate?.makeLeadingSwipeActions(for: conversation, isArchived: configuration.archived)
    }

    private func makeTrailingSwipeActions(for conversation: ConversationEntity) -> UISwipeActionsConfiguration? {
        let objectID = conversation.objectID
        return actionDelegate?.makeTrailingSwipeActions(
            for: conversation,
            isArchived: configuration.archived,
            sourceView: { [weak self] in
                guard let self, let indexPath = dataSource.indexPath(for: objectID) else {
                    return nil
                }
                return collectionView.cellForItem(at: indexPath)
            },
            willDelete: { [weak self] in
                self?.selectionManager.clearSelectionIfNeeded(for: objectID)
            }
        )
    }

    // MARK: - Helpers

    private func conversation(for indexPath: IndexPath) -> ConversationEntity? {
        guard let id = dataSource.itemIdentifier(for: indexPath) else {
            return nil
        }
        return provider.conversation(for: id)
    }

    private func groupCallTriggered(forItemWith id: NSManagedObjectID) {
        let group: ThreemaFramework.Group? = businessInjector.entityManager.performAndWait { [weak self] in
            guard let self,
                  let conversation = provider.conversation(for: id),
                  conversation.isGroup else {
                return nil
            }
            return businessInjector.groupManager.getGroup(conversation: conversation)
        }

        guard let group else {
            DDLogError("[ConversationList] Group call tapped but no group for item")
            return
        }

        startGroupCall(group, .join)
    }

    // MARK: - Notification observers

    private func addNotificationObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(colorThemeChanged),
            name: NSNotification.Name(rawValue: kNotificationColorThemeChanged),
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(unreadMessageCountChanged(_:)),
            name: NSNotification.Name(rawValue: kNotificationMessagesCountChanged),
            object: nil
        )
        if !configuration.archived {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(changedManagedObjects(_:)),
                name: DatabaseContext.changedManagedObjects,
                object: nil
            )
        }
        blockObservers += [
            Notification.Name.ownWorkAvailabilityStatusChangedName,
            UIContentSizeCategory.didChangeNotification,
        ].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateHeaderIfNeeded()
            }
        }
    }

    @objc private func colorThemeChanged() {
        guard !configuration.archived else {
            return
        }
        Colors.update(searchBar: searchController.searchBar)
    }

    // MARK: - Work status banner

    private func updateHeaderIfNeeded() {
        guard let banner = workStatusBanner else {
            return
        }

        let ownStatus = businessInjector.workAvailabilityStatusManager.ownStatus()
        banner.isHidden = ownStatus.category == .none
        if !banner.isHidden {
            banner.status = ownStatus
        }

        layoutWorkStatusBanner()
    }

    /// Places the banner above the first row and reserves its height in the content inset
    private func layoutWorkStatusBanner() {
        guard let banner = workStatusBanner else {
            return
        }

        let width = collectionView.bounds.width
        let height: CGFloat =
            if banner.isHidden || width == 0 {
                0
            }
            else {
                banner.systemLayoutSizeFitting(
                    CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                    withHorizontalFittingPriority: .required,
                    verticalFittingPriority: .fittingSizeLevel
                ).height
            }

        banner.frame = CGRect(x: 0, y: -height, width: width, height: height)

        guard height != bannerHeight else {
            return
        }

        // Keep the banner in view when the list was scrolled to the top, as a table header would be
        let isScrolledToTop = collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top
        bannerHeight = height
        collectionView.contentInset.top = height
        if isScrolledToTop {
            collectionView.contentOffset.y = -collectionView.adjustedContentInset.top
        }
    }

    private func changeOwnWorkAvailabilityStatus() {
        guard appFlavorService.isWork else {
            return
        }

        delegate?.modalTriggered(.workAvailabilityStatus)
    }

    // MARK: - Archived footer

    private func updateArchivedButton() {
        guard !configuration.archived else {
            return
        }

        let em = businessInjector.entityManager
        let count = em.performAndWait {
            em.entityFetcher.archivedConversationEntitiesCount()
        }

        let previousState = archivedButtonState
        var buttonConfig = archivedChatsButton.configuration ?? .plain()
        let listIsEmpty = dataSource.snapshot().numberOfItems == 0

        if count > 0 {
            buttonConfig.title = #localize("archived_chats")
            buttonConfig.image = UIImage(systemName: "chevron.forward")
            archivedChatsButton.isEnabled = true
            archivedChatsButton.isHidden = false
            archivedButtonCollapseConstraint.isActive = false
            
            hasArchivedChats = true
        }
        else if !listIsEmpty {
            buttonConfig.title = #localize("no_archived_chats")
            buttonConfig.image = nil
            archivedChatsButton.isEnabled = false
            archivedChatsButton.isHidden = false
            archivedButtonCollapseConstraint.isActive = false
            
            hasArchivedChats = false
        }
        else {
            archivedChatsButton.isHidden = true
            archivedButtonCollapseConstraint.isActive = true
            
            hasArchivedChats = false
        }

        archivedChatsButton.configuration = buttonConfig

        // Invalidating the layout rebuilds the list section, which disturbs an open swipe, so only do it when the
        // footer changed
        guard archivedButtonState != previousState else {
            return
        }
        
        collectionView.collectionViewLayout.invalidateLayout()
        
        // Update archived button in edit menu
        editButton = currentEditButton()
        updateNavigationBarButtons()
    }

    private var archivedButtonState: (isHidden: Bool, isEnabled: Bool, title: String?) {
        (archivedChatsButton.isHidden, archivedChatsButton.isEnabled, archivedChatsButton.configuration?.title)
    }

    // MARK: - Unread badge

    @objc private func unreadMessageCountChanged(_ notification: Notification) {
        guard !configuration.archived else {
            return
        }

        let unread: Int = notification.userInfo?[kKeyUnread] as? Int ?? 0

        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            let selectedConversationUnreadCount = self.selectedConversation?.managedObjectContext?.performAndWait {
                self.selectedConversation?.unreadMessageCount.intValue
            }

            guard selectedConversationUnreadCount == 0 || selectedConversationUnreadCount != unread else {
                return
            }

            self.setBackButton(unread: unread)
        }
    }

    /// Conversations changed outside of the app (e.g. by the notification extension) also change the app badge
    @objc private func changedManagedObjects(_ notification: Notification) {
        guard let refreshedObjectIDs = notification
            .userInfo?[DatabaseContext.refreshedObjectIDsKey] as? Set<NSManagedObjectID>,
            refreshedObjectIDs.contains(where: { $0.entity == ConversationEntity.entity() }) else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            self?.scheduleUnreadMessagesCountUpdate()
        }
    }

    /// Debounced, as changed objects are often reported in quick succession
    private func scheduleUnreadMessagesCountUpdate() {
        unreadMessagesCountUpdate?.cancel()

        let update = DispatchWorkItem { [weak self] in
            self?.notificationManager.updateUnreadMessagesCount()
        }
        unreadMessagesCountUpdate = update
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100), execute: update)
    }

    private func setBackButton(unread: Int) {
        backButtonUnreadCount = unread
        unreadCountBackButtonProvider.makeBackButton(unread: unread) { [weak self] backButton in
            self?.navigationItem.backBarButtonItem = backButton
        }
    }
}

// MARK: - UICollectionViewDelegate

extension ConversationListViewController: UICollectionViewDelegate {

    func collectionView(
        _ collectionView: UICollectionView,
        didSelectItemAt indexPath: IndexPath
    ) {
        if isEditing {
            collectionView.selectItem(at: indexPath, animated: true, scrollPosition: [])
            updateToolbarButtonTitles()
            setToolbarItems()
            return
        }

        guard let conversation = conversation(for: indexPath) else {
            DDLogError("Could not select cell because there was no conversation for its indexPath")
            return
        }

        selectionManager.select(conversation: conversation)

        if searchController.isActive {
            searchController.isActive = false
        }

        delegate?.didSelectConversation(conversation: conversation)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        didDeselectItemAt indexPath: IndexPath
    ) {
        updateToolbarButtonTitles()
        setToolbarItems()
    }

    func collectionView(
        _ collectionView: UICollectionView,
        shouldBeginMultipleSelectionInteractionAt indexPath: IndexPath
    ) -> Bool {
        true
    }

    func collectionView(
        _ collectionView: UICollectionView,
        didBeginMultipleSelectionInteractionAt indexPath: IndexPath
    ) {
        guard !isEditing else {
            return
        }
        showToolbar()
        didStartMultiselect = true
        updateNavigationBarContent()
    }

    func collectionViewDidEndMultipleSelectionInteraction(_ collectionView: UICollectionView) {
        guard didStartMultiselect else {
            return
        }
        if collectionView.indexPathsForSelectedItems?.isEmpty ?? true {
            hideToolbar()
            didStartMultiselect = false
            updateNavigationBarContent()
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isEditing else {
            return nil
        }

        guard let conversation = conversation(for: indexPath) else {
            return nil
        }

        guard conversation.conversationCategory != .private else {
            return nil
        }

        selectionManager.select(conversation: conversation)

        return UIContextMenuConfiguration(identifier: nil) { [weak self] in
            self?.delegate?.previewViewController(for: conversation)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let previewViewController = animator.previewViewController else {
            DDLogWarn("Unable to display chat after long press")
            return
        }

        animator.addCompletion { [delegate, previewViewController] in
            delegate?.didCommitPreview(previewViewController)
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateNavigationBarContent()
    }
}
