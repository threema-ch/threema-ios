import SwiftUI
import ThreemaFramework
import ThreemaMacros
import UIKit

protocol StartChatContactSelectionHandler: ItemListSearchResultSelectionHandler { }

final class StartChatViewController: ThemedViewController {

    // MARK: - Private properties

    private let businessInjector: any BusinessInjectorProtocol

    /// Called after this screen dismissed itself
    private let didSelectContact: (ContactEntity) -> Void

    private lazy var provider = ContactListProvider()
    private lazy var cellProvider = ContactListCellProvider()
    private lazy var tableViewController = StartChatContactListTableViewController(
        cellProvider: cellProvider,
        provider: provider,
        businessInjector: businessInjector,
        style: .insetGrouped
    )
    /// Searching filters the contacts shown directly
    private lazy var searchController: UISearchController = {
        var controller = UISearchController(searchResultsController: nil)
        controller.delegate = self
        controller.searchResultsUpdater = self
        controller.obscuresBackgroundDuringPresentation = false
        controller.hidesNavigationBarDuringPresentation = false
        controller.searchBar.placeholder = #localize("contact_list_search_bar_placeholder")
        return controller
    }()

    // MARK: - Lifecycle

    init(
        businessInjector: any BusinessInjectorProtocol,
        didSelectContact: @escaping (ContactEntity) -> Void
    ) {
        self.businessInjector = businessInjector
        self.didSelectContact = didSelectContact
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        
        navigationItem.title = #localize("start_chat_title")
        navigationItem.leftBarButtonItem = UIBarButtonItem.cancelButton(target: self, selector: #selector(cancelTapped))
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        
        setupViews()
    }

    // MARK: - Configuration
    
    @objc private func cancelTapped() {
        // Make sure we dismiss even when search is active
        let presenter = presentingViewController ?? self
        presenter.dismiss(animated: true)
    }

    private func setupViews() {
        tableViewController.delegate = self
        tableViewController.view.translatesAutoresizingMaskIntoConstraints = false
        
        addChild(tableViewController)
        view.addSubview(tableViewController.view)
        view.backgroundColor = .systemGroupedBackground
        
        NSLayoutConstraint.activate([
            tableViewController.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            tableViewController.view.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            tableViewController.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableViewController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        
        tableViewController.didMove(toParent: self)
    }
    
    override func updateColors() {
        super.updateColors()
        
        view.backgroundColor = Colors.backgroundGroupedViewController
    }
}

// MARK: - StartChatContactSelectionHandler

extension StartChatViewController: StartChatContactSelectionHandler {
    func didSelect(id: ItemID) {
        presentingViewController?.dismiss(animated: true) { [businessInjector, didSelectContact] in
            guard let entity = businessInjector.entityManager.entityFetcher.contactEntity(with: id) else {
                assertionFailure("Contact entity not found.")
                return
            }

            didSelectContact(entity)
        }
    }
    
    func didDeselect(id: ItemID) {
        // no-op, not multiselect
    }
    
    func selectionFor(id: ItemID) -> Bool {
        false
    }
}

// MARK: - UISearchControllerDelegate

extension StartChatViewController: UISearchControllerDelegate {
    func didDismissSearchController(_ searchController: UISearchController) {
        tableViewController.cancelFiltering()
    }
}

// MARK: - UISearchResultsUpdating

extension StartChatViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        guard searchController.isActive else {
            return
        }

        tableViewController.filterContacts(matching: searchController.searchBar.text ?? "")
    }
}
