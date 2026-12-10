import CocoaLumberjackSwift
import ThreemaFramework

final class GlobalSearchResultsViewController: ThemedViewController {
    
    // MARK: - Private properties
        
    private let entityManager: EntityManager
    private let userSettings: any UserSettingsProtocol
    private let settingsStore: any SettingsStoreProtocol
    private weak var selectionDelegate: (any ConversationSelecting)?

    private weak var searchController: UISearchController?
        
    // MARK: - Views
    
    /// The table view set as first sub view
    private lazy var tableView: UITableView = {
        // Use `.grouped` for best design style
        let tableView = UITableView(frame: .zero, style: .grouped)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.keyboardDismissMode = .onDrag

        tableView.backgroundColor = Colors.plainBackgroundTableView
        
        return tableView
    }()
    
    // This needs to be public since they are set on the `ConversationListViewController`
    public lazy var searchScopeButtonTitles: [String] = [
        GlobalSearchConversationScope.all.title,
        GlobalSearchConversationScope.oneToOne.title,
        GlobalSearchConversationScope.groups.title,
        GlobalSearchConversationScope.archived.title,
    ]
       
    private lazy var dataSource = GlobalSearchDataSource(
        tableview: tableView,
        entityManager: entityManager,
        userSettings: userSettings,
        settingsStore: settingsStore
    )

    // MARK: - Lifecycle

    /// Create a new chat search results controller
    /// - Parameters:
    ///   - entityManager: Entity manager used to fetch messages shown in search results
    ///   - userSettings: Decides whether private chats are searched
    ///   - settingsStore: Used to render message previews
    ///   - selectionDelegate: Receives the selected conversation or message
    init(
        entityManager: EntityManager,
        userSettings: any UserSettingsProtocol,
        settingsStore: any SettingsStoreProtocol,
        selectionDelegate: (any ConversationSelecting)?
    ) {
        self.entityManager = entityManager
        self.userSettings = userSettings
        self.settingsStore = settingsStore
        self.selectionDelegate = selectionDelegate
        super.init(nibName: nil, bundle: nil)
    }
    
    @available(*, unavailable)
    override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        fatalError("No available")
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        configureTableView()
    }
    
    // MARK: - Public functions
    
    public func setSearchController(_ controller: UISearchController) {
        searchController = controller
    }
    
    // MARK: - Configuration
        
    private func configureTableView() {
        view.addSubview(tableView)
        tableView.delegate = self
        tableView.dataSource = dataSource
        
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
    
    // MARK: - Updates
    
    override func updateColors() {
        super.updateColors()
        
        tableView.backgroundColor = Colors.plainBackgroundTableView
        
        for cell in tableView.visibleCells {
            if let globalSearchResultsTableViewCell = cell as? GlobalSearchResultsTableViewCell {
                globalSearchResultsTableViewCell.updateColors()
            }
            else if let conversationTableViewCell = cell as? ConversationTableViewCell {
                conversationTableViewCell.updateColors()
            }
        }
    }
}

// MARK: - UITableViewDelegate

extension GlobalSearchResultsViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, estimatedHeightForHeaderInSection section: Int) -> CGFloat {
        guard let section = globalSearchSection(for: section) else {
            return 0
        }
        
        // To not end up with a default space for sections with no header we set the height to 0 for them. For the rest
        // we just let the system calculate the correct height
        if section.localizedTitle == nil {
            return 0
        }
        else {
            return UITableView.automaticDimension
        }
    }
    
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let section = globalSearchSection(for: section) else {
            return nil
        }
        
        guard let localizedSectionTitle = section.localizedTitle else {
            return nil
        }
        
        let headerView = tableView.dequeueReusableHeaderFooterView(
            withIdentifier: SearchContentConfigurations.contentConfigurationSectionHeaderIdentifier
        )
        headerView?.contentConfiguration = SearchContentConfigurations.contentConfigurationForSectionHeader(
            with: localizedSectionTitle
        )
        
        return headerView
    }
    
    private func globalSearchSection(for sectionIndex: Int) -> GlobalSearch.Section? {
        let sectionIdentifiers = dataSource.snapshot().sectionIdentifiers
        
        // This should always be true, but just to be safe
        guard sectionIndex >= 0, sectionIndex < sectionIdentifiers.count else {
            return nil
        }
        
        return sectionIdentifiers[sectionIndex]
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        
        if case let .messageToken(token) = dataSource.itemIdentifier(for: indexPath) {
            guard let searchController else {
                return
            }
            
            let currentTokenCount = searchController.searchBar.searchTextField.tokens.count
            searchController.searchBar.searchTextField.insertToken(token.searchToken, at: currentTokenCount)
            searchController.searchBar.text = ""
        }
        
        if case let .conversation(conversationID) = dataSource.itemIdentifier(for: indexPath) {
            entityManager.performAndWait {
                guard let conversation = self.entityManager.entityFetcher
                    .existingObject(with: conversationID) as? ConversationEntity else {
                    return
                }

                self.selectionDelegate?.didSelectConversation(conversation: conversation)
            }
        }

        if case let .message(messageID) = dataSource.itemIdentifier(for: indexPath) {
            entityManager.performAndWait {
                guard let message = self.entityManager.entityFetcher
                    .existingObject(with: messageID) as? BaseMessageEntity else {
                    return
                }

                self.selectionDelegate?.didSelectMessage(message, in: message.conversation)
            }
        }
    }
    
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let height = scrollView.frame.size.height
        let contentYOffset = scrollView.contentOffset.y
        let scrollViewContentHeight = scrollView.contentSize.height
        let distanceFromBottom = scrollViewContentHeight - contentYOffset - 200
        
        // We only load when we are close but not at the bottom
        if distanceFromBottom < height {
            dataSource.loadMoreMessages()
        }
    }
}

// MARK: - UISearchControllerDelegate, UISearchResultsUpdating

extension GlobalSearchResultsViewController: UISearchControllerDelegate, UISearchResultsUpdating {

    /// Installs the scope titles on the first presentation, and never removes them again.
    func willPresentSearchController(_ searchController: UISearchController) {
        guard searchController.searchBar.scopeButtonTitles == nil else {
            return
        }

        searchController.searchBar.scopeButtonTitles = searchScopeButtonTitles
    }

    func updateSearchResults(for searchController: UISearchController) {
        
        // This is also called when the search appears/disappears, so we use it to directly show and hide the results
        // controller and scope buttons
        searchController.showsSearchResultsController = searchController.isActive
        searchController.searchBar.showsScopeBar = searchController.isActive
        
        // Update the results depending on current values
        let searchText = searchController.searchBar.text ?? ""
        let selectedTokens = searchController.searchBar.searchTextField.tokens
            .compactMap { $0.representedObject as? GlobalSearchMessageToken }
        let scope = GlobalSearchConversationScope(
            rawValue: searchController.searchBar.selectedScopeButtonIndex
        ) ?? .all
        
        Task.detached(priority: .background) { [self] in
            await dataSource.updateSearchResults(for: searchText, with: selectedTokens, in: scope)
        }
    }
}
