import Foundation
import SwiftUI
import ThreemaMacros

protocol MediaBrowserTapDelegate: AnyObject {
    func didTap(message objectID: NSManagedObjectID)
    func selectionChanged()
}

/// Selection of the grid and the lists, used for the selection toolbar
protocol MediaBrowserSelectableView: UICollectionView {
    var allSelected: Bool { get }
    var selectedCount: Int { get }
    var totalCount: Int { get }
    var selectedObjectIDs: [NSManagedObjectID] { get }

    func startSelection()
    func cancelSelection()
    func selectAll()
    func deselectAll()
}

/// View controller for the grid and the file list collection views
final class MediaBrowserCollectionViewController: UIViewController, MediaBrowserTapDelegate {
    
    // MARK: - Types
    enum Segments: Int, CaseIterable {
        case media
        case files
        
        var localizedTitle: String {
            switch self {
            case .media:
                #localize("media_browser_segment_media")
            case .files:
                #localize("media_browser_segment_files")
            }
        }
    }
    
    enum Configuration {
        static let navigationBarAnimationDuration = 0.2
        static let segmentedControlInsets = NSDirectionalEdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16)
    }
    
    // MARK: - Private properties

    private let mediaManager: MediaBrowserItemManager
    private let makeFilesManager: () -> MediaBrowserItemManager
    private let onSelectMediaItem: (NSManagedObjectID) -> Void
    private let onClose: () -> Void
    /// Checked on use, the MDM policy can change while the browser is open
    private let isShareMediaDisabled: () -> Bool

    /// Grid and file list start at their end, each the first time it is shown
    private var segmentsScrolledToEnd = Set<Segments>()
    
    // MARK: - Subviews
    
    private lazy var closeButtonItem: UIBarButtonItem =
        UIBarButtonItem.closeButton(target: self, selector: #selector(dismissAction))
    
    private lazy var startSelectionItem: UIBarButtonItem =
        UIBarButtonItem.selectButton(target: self, selector: #selector(startSelection))
    
    private lazy var cancelSelectionItem: UIBarButtonItem =
        UIBarButtonItem.cancelButton(target: self, selector: #selector(cancelSelection))
    
    private lazy var selectAllItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            title: #localize("select_all"),
            style: .plain,
            target: self,
            action: #selector(selectAllTapped)
        )
        item.tintColor = .label
        
        return item
    }()
    
    private lazy var selectionToolbar: UIToolbar = {
        let toolbar = UIToolbar()
        toolbar.isHidden = true
        
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        
        return toolbar
    }()
    
    private lazy var selectionToolbarConstraints: [NSLayoutConstraint] = [
        selectionToolbar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
        selectionToolbar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        selectionToolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
    ]
    
    private lazy var deleteButton = UIBarButtonItem.deleteButton(target: self, selector: #selector(didTapDelete))

    private lazy var shareButton = UIBarButtonItem.shareButton(target: self, selector: #selector(didTapShare))

    private lazy var spacer = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)

    private lazy var selectionCountLabel: UILabel = {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .headline)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var selectionCountContainer: UIView = {
        if #available(iOS 26.0, *) {
            let glassView = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            glassView.translatesAutoresizingMaskIntoConstraints = false
            glassView.cornerConfiguration = .uniformCorners(
                radius: UICornerRadius(floatLiteral: 30)
            )
            glassView.contentView.addSubview(selectionCountLabel)
           
            NSLayoutConstraint.activate([
                selectionCountLabel.leadingAnchor.constraint(equalTo: glassView.contentView.leadingAnchor, constant: 12),
                selectionCountLabel.trailingAnchor.constraint(
                    equalTo: glassView.contentView.trailingAnchor,
                    constant: -12
                ),
                selectionCountLabel.centerYAnchor.constraint(equalTo: glassView.contentView.centerYAnchor),
            ])
            
            return glassView
        }
        else {
            let view = UIView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(selectionCountLabel)
            NSLayoutConstraint.activate([
                selectionCountLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                selectionCountLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                selectionCountLabel.topAnchor.constraint(equalTo: view.topAnchor),
                selectionCountLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
            return view
        }
    }()
    
    private lazy var selectionCountConstraints: [NSLayoutConstraint] = [
        selectionCountContainer.centerXAnchor.constraint(equalTo: selectionToolbar.centerXAnchor),
        selectionCountContainer.centerYAnchor.constraint(equalTo: selectionToolbar.centerYAnchor),
        selectionCountContainer.heightAnchor.constraint(equalTo: selectionToolbar.heightAnchor),
    ]

    private lazy var segmentedControl: UISegmentedControl = {
        let items = Segments.allCases.map(\.localizedTitle)
        let control = UISegmentedControl(items: items)
        control.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        control.selectedSegmentIndex = 0
        return control
    }()
    
    /// Row below the navigation bar, looking like a part of it
    private lazy var segmentedControlBar: UIView = {
        let bar: UIView
        if #available(iOS 26.0, *) {
            // Extends the scroll edge effect of the navigation bar below the row
            bar = UIView()
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.scrollView = gridCollectionView
            interaction.edge = .top
            bar.addInteraction(interaction)
        }
        else {
            // Same material as the navigation bar, which always shows its background in the grid
            bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        }

        let contentView = (bar as? UIVisualEffectView)?.contentView ?? bar
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(segmentedControl)
        NSLayoutConstraint.activate([
            segmentedControl.leadingAnchor.constraint(
                equalTo: contentView.safeAreaLayoutGuide.leadingAnchor,
                constant: Configuration.segmentedControlInsets.leading
            ),
            segmentedControl.trailingAnchor.constraint(
                equalTo: contentView.safeAreaLayoutGuide.trailingAnchor,
                constant: -Configuration.segmentedControlInsets.trailing
            ),
            segmentedControl.topAnchor.constraint(
                equalTo: contentView.topAnchor,
                constant: Configuration.segmentedControlInsets.top
            ),
            segmentedControl.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor,
                constant: -Configuration.segmentedControlInsets.bottom
            ),
        ])

        bar.translatesAutoresizingMaskIntoConstraints = false
        return bar
    }()

    private lazy var gridCollectionView: MediaBrowserGridCollectionView = {
        let grid = MediaBrowserGridCollectionView(
            mediaManager: mediaManager,
            tapDelegate: self
        )
        
        grid.translatesAutoresizingMaskIntoConstraints = false
        
        return grid
    }()
    
    private lazy var gridConstraints: [NSLayoutConstraint] = [
        gridCollectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        gridCollectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        gridCollectionView.topAnchor.constraint(equalTo: view.topAnchor),
        gridCollectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ]
    
    /// Created on first use, so files are only fetched if the segment is shown
    private lazy var filesManager = makeFilesManager()

    private lazy var fileListCollectionView: MediaBrowserFileListCollectionView = {
        let fileList = MediaBrowserFileListCollectionView(
            filesManager: filesManager,
            tapDelegate: self
        )
        
        fileList.translatesAutoresizingMaskIntoConstraints = false
        
        return fileList
    }()
    
    private lazy var fileListConstraints: [NSLayoutConstraint] = [
        fileListCollectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        fileListCollectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        fileListCollectionView.topAnchor.constraint(equalTo: view.topAnchor),
        fileListCollectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ]
    
    // MARK: - Lifecycle
    
    /// - Parameters:
    ///   - mediaManager: Manager of the media shown in the grid
    ///   - makeFilesManager: Creates the manager of the files shown in the file list, called when it is first shown
    ///   - onSelectMediaItem: Called when a media item in the grid is tapped
    ///   - onClose: Called when the close button is tapped
    ///   - isShareMediaDisabled: Whether MDM disables sharing media, previews pass a value as they cannot set up MDM
    init(
        mediaManager: MediaBrowserItemManager,
        makeFilesManager: @escaping () -> MediaBrowserItemManager,
        onSelectMediaItem: @escaping (NSManagedObjectID) -> Void,
        onClose: @escaping () -> Void,
        isShareMediaDisabled: @escaping () -> Bool = { MDMSetup().disableShareMedia() }
    ) {
        self.mediaManager = mediaManager
        self.makeFilesManager = makeFilesManager
        self.onSelectMediaItem = onSelectMediaItem
        self.onClose = onClose
        self.isShareMediaDisabled = isShareMediaDisabled
        
        super.init(nibName: nil, bundle: nil)
        
        isModalInPresentation = true

        configureLayout()
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // The initial scroll position needs the insets, which are only final in the window
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        // The grid starts below the row, which is placed in this additional safe area
        let barHeight = segmentedControlBar.bounds.height
        if additionalSafeAreaInsets.top != barHeight {
            additionalSafeAreaInsets.top = barHeight
        }

        scrollToEndIfFirstShown()
    }

    /// We start at the end of the grid or file list with the number of items. Only in the window all insets are known.
    private func scrollToEndIfFirstShown() {
        let segment = selectedSegment
        let collectionView = shownView
        guard !segmentsScrolledToEnd.contains(segment), view.window != nil else {
            return
        }

        // A newly shown file list is not laid out yet, and headers and footer have estimated heights. The content
        // height must be final.
        collectionView.layoutIfNeeded()
        guard collectionView.contentSize.height > 0 else {
            return
        }
        segmentsScrolledToEnd.insert(segment)

        // Rows of the file list only get their real height when laid out, scrolling to the last item lays out the
        // rows at the end. The footer is below it.
        if let lastSection = (0..<collectionView.numberOfSections).last(where: {
            collectionView.numberOfItems(inSection: $0) > 0
        }) {
            let lastItem = collectionView.numberOfItems(inSection: lastSection) - 1
            collectionView.scrollToItem(
                at: IndexPath(item: lastItem, section: lastSection),
                at: .bottom,
                animated: false
            )
            collectionView.layoutIfNeeded()
        }

        let insets = collectionView.adjustedContentInset
        let endOffset = collectionView.contentSize.height + insets.bottom - collectionView.bounds.height
        collectionView.contentOffset.y = max(endOffset, -insets.top)
    }
    
    // MARK: - Layout
    
    private func configureLayout() {
        title = #localize("media_browser_title")
        navigationItem.leftBarButtonItem = startSelectionItem
        navigationItem.rightBarButtonItem = closeButtonItem
        
        if #unavailable(iOS 26.0) {
            // Matches the row below, also when the grid is scrolled to the top
            let appearance = UINavigationBarAppearance()
            appearance.configureWithDefaultBackground()
            navigationItem.scrollEdgeAppearance = appearance
        }

        view.addSubview(segmentedControlBar)
        NSLayoutConstraint.activate([
            segmentedControlBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            segmentedControlBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            segmentedControlBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
        ])
        
        view.addSubview(selectionToolbar)
        NSLayoutConstraint.activate(selectionToolbarConstraints)
        
        var items: [UIBarButtonItem] = [deleteButton, spacer]
        if !isShareMediaDisabled() {
            items.append(shareButton)
        }
        selectionToolbar.setItems(items, animated: false)

        // To not have a bar button item with interaction, we must add the count directly as a subview
        selectionToolbar.addSubview(selectionCountContainer)
        NSLayoutConstraint.activate(selectionCountConstraints)
        
        showGrid()
    }
    
    private func showGrid() {
        view.insertSubview(gridCollectionView, at: 0)
        NSLayoutConstraint.activate(gridConstraints)
        updateScrollEdgeInteraction(for: gridCollectionView)
    }
    
    private func hideGrid() {
        gridCollectionView.cancelSelection()
        gridCollectionView.removeFromSuperview()
    }
    
    private func showFileList() {
        view.insertSubview(fileListCollectionView, at: 0)
        NSLayoutConstraint.activate(fileListConstraints)
        updateScrollEdgeInteraction(for: fileListCollectionView)
        // Scrolls the file list to its end on the first show
        view.setNeedsLayout()
    }
    
    private func hideFileList() {
        fileListCollectionView.cancelSelection()
        fileListCollectionView.removeFromSuperview()
    }

    private var selectedSegment: Segments {
        Segments(rawValue: segmentedControl.selectedSegmentIndex) ?? .media
    }

    private var shownView: any MediaBrowserSelectableView {
        switch selectedSegment {
        case .media:
            gridCollectionView
        case .files:
            fileListCollectionView
        }
    }

    private var shownManager: MediaBrowserItemManager {
        switch selectedSegment {
        case .media:
            mediaManager
        case .files:
            filesManager
        }
    }

    /// The navigation bar and the scroll edge effect of the row follow the shown collection view
    private func updateScrollEdgeInteraction(for scrollView: UIScrollView) {
        // Otherwise the navigation bar keeps tracking the first collection view UIKit found, the grid
        setContentScrollView(scrollView, for: .top)

        guard #available(iOS 26.0, *) else {
            return
        }

        for case let interaction as UIScrollEdgeElementContainerInteraction in segmentedControlBar.interactions {
            interaction.scrollView = scrollView
        }
    }
    
    // MARK: - Actions
    
    @objc private func segmentChanged() {
        cancelSelection()
        
        switch selectedSegment {
        case .media:
            hideFileList()
            showGrid()
            
        case .files:
            hideGrid()
            showFileList()
        }
    }
    
    @objc private func dismissAction() {
        onClose()
    }
    
    @objc private func didTapShare() {
        guard !isShareMediaDisabled() else {
            return
        }

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        shareButton.customView = spinner

        Task { [weak self] in
            guard let self else {
                return
            }
            
            await shownManager.shareMessages(
                with: shownView.selectedObjectIDs,
                source: shareButton,
                presentationController: self
            )
            shareButton.customView = nil
            cancelSelection()
        }
    }
        
    @objc private func didTapDelete() {
        UIAlertTemplate.showDestructiveAlert(
            owner: self,
            title: #localize("media_browser_delete_selected_title"),
            message: nil,
            titleDestructive: #localize("delete")
        ) { [weak self] _ in
            guard let self else {
                return
            }
                
            shownManager.deleteMessages(with: shownView.selectedObjectIDs)
            cancelSelection()
        }
    }
    
    // MARK: - Selection
    
    @objc private func startSelection() {
        selectionChanged()

        UIView.animate(withDuration: Configuration.navigationBarAnimationDuration) { [weak self] in
            guard let self else {
                return
            }
            
            navigationItem.leftBarButtonItem = selectAllItem
            navigationItem.rightBarButtonItems = [cancelSelectionItem]
            selectionToolbar.isHidden = false
            
        } completion: { [weak self] _ in
            self?.shownView.startSelection()
        }
    }
    
    @objc private func cancelSelection() {
        UIView.animate(withDuration: Configuration.navigationBarAnimationDuration) { [weak self] in
            guard let self else {
                return
            }
            
            navigationItem.leftBarButtonItem = startSelectionItem
            navigationItem.rightBarButtonItems = [closeButtonItem]
            selectionToolbar.isHidden = true
            
        } completion: { [weak self] _ in
            self?.shownView.cancelSelection()
        }
    }
    
    @objc private func selectAllTapped() {
        if shownView.allSelected {
            shownView.deselectAll()
        }
        else {
            shownView.selectAll()
        }
        
        selectionChanged()
    }

    // MARK: - MediaBrowserTapDelegate
    
    func selectionChanged() {
        let allSelected = shownView.allSelected
        let selectedCount = shownView.selectedCount

        selectionCountLabel.text = String.localizedStringWithFormat(
            #localize("media_browser_selection_count"),
            selectedCount,
            shownView.totalCount
        )
        
        if selectedCount == 0 {
            deleteButton.isEnabled = false
            shareButton.isEnabled = false
        }
        else {
            deleteButton.isEnabled = true
            shareButton.isEnabled = true
        }
        
        UIView.animate(withDuration: Configuration.navigationBarAnimationDuration) { [weak self] in
            guard let self else {
                return
            }
            
            selectAllItem.title = allSelected ? #localize("deselect_all") : #localize("select_all")
        }
    }
    
    func didTap(message objectID: NSManagedObjectID) {
        let segment = selectedSegment
        let manager = shownManager

        // Not only file messages, the grid also shows legacy image and video messages
        guard let message = manager.message(for: objectID, as: FileMessageProvider.self) else {
            return
        }
        
        // Several items can be downloaded quickly, the pager is only opened for downloaded media or to explain missing
        // data
        switch message.blobDisplayState {
        case .remote:
            manager.download(objectID)
            
        case .processed, .pending, .uploading, .uploaded, .sendingError:
            if case .outgoing(.pendingDownload) = message.dataState {
                manager.download(objectID)
                return
            }
            
            switch segment {
            case .media:
                onSelectMediaItem(objectID)
            case .files:
                presentFilePreview(for: message)
            }
            
        case .downloading:
            manager.cancelDownload(objectID)
            
        case .dataDeleted, .fileNotFound:
            // The pager only shows media, the file row already shows the state
            if segment == .media {
                onSelectMediaItem(objectID)
            }
        }
    }

    /// Same preview as in the chat
    private func presentFilePreview(for message: FileMessageProvider) {
        guard let fileMessageEntity = message as? FileMessageEntity else {
            return
        }

        let controller = UIHostingController(rootView: FileMessagePreviewView(fileMessageEntity: fileMessageEntity))
        controller.modalPresentationStyle = .overFullScreen
        present(controller, animated: true)
    }

    // MARK: - Zoom transition

    /// Cell of the item for the zoom transition from and to the pager
    func zoomSourceCell(for objectID: NSManagedObjectID) -> MediaBrowserGridCollectionViewCell? {
        // The initial scroll position is set on the first layout, which must not move the item away afterwards
        view.layoutIfNeeded()
        return gridCollectionView.visibleCell(for: objectID) as? MediaBrowserGridCollectionViewCell
    }
}

// MARK: - Preview

#if DEBUG

    #Preview {
        let previewData = MediaBrowserPreviewData()
        let mediaManager = previewData.makeItemManager(kind: .media)
        let navigationController = UINavigationController()
        navigationController.viewControllers = [
            MediaBrowserCollectionViewController(
                mediaManager: mediaManager,
                makeFilesManager: {
                    previewData.makeItemManager(kind: .files)
                },
                onSelectMediaItem: { [weak navigationController] objectID in
                    let pageViewController = MediaBrowserPageViewController(
                        mediaManager: mediaManager,
                        objectID: objectID,
                        onClose: { },
                        isShareMediaDisabled: { false }
                    )
                    navigationController?.pushViewController(pageViewController, animated: true)
                },
                onClose: { },
                isShareMediaDisabled: { false }
            ),
        ]
        return navigationController
    }

#endif
