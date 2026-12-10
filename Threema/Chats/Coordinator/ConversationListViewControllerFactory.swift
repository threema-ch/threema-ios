import GroupCalls
import ThreemaFramework

struct ConversationListViewControllerFactory {
    private let businessInjector: any BusinessInjectorProtocol
    private let appFlavorService: any AppFlavorServiceProtocol
    private let messageDraftStore: any MessageDraftStoreProtocol
    private let globalGroupCallManager: GlobalGroupCallManagerSingleton
    private let isRegularSizeClass: () -> Bool
    private let isAppInBackground: () -> Bool
    private let startGroupCall: (Group, GroupCallUserIntent) -> Void

    init(
        businessInjector: any BusinessInjectorProtocol,
        appFlavorService: any AppFlavorServiceProtocol,
        messageDraftStore: any MessageDraftStoreProtocol,
        globalGroupCallManager: GlobalGroupCallManagerSingleton,
        isRegularSizeClass: @autoclosure @escaping () -> Bool,
        isAppInBackground: @autoclosure @escaping () -> Bool,
        startGroupCall: @escaping (Group, GroupCallUserIntent) -> Void
    ) {
        self.businessInjector = businessInjector
        self.appFlavorService = appFlavorService
        self.messageDraftStore = messageDraftStore
        self.globalGroupCallManager = globalGroupCallManager
        self.isRegularSizeClass = isRegularSizeClass
        self.isAppInBackground = isAppInBackground
        self.startGroupCall = startGroupCall
    }

    func makeActive(
        actionDelegate: any ConversationListActionDelegate,
        delegate: (any ConversationListViewControllerDelegate)?
    ) -> ConversationListViewController {
        let viewController = make(
            configuration: .active(hidePrivateChats: businessInjector.userSettings.hidePrivateChats),
            actionDelegate: actionDelegate,
            delegate: delegate
        )

        viewController.title = ThreemaTab(.conversations).title

        return viewController
    }

    func makeArchived(
        actionDelegate: any ConversationListActionDelegate,
        delegate: (any ConversationListViewControllerDelegate)?
    ) -> ConversationListViewController {
        make(
            configuration: .archived(hidePrivateChats: businessInjector.userSettings.hidePrivateChats),
            actionDelegate: actionDelegate,
            delegate: delegate
        )
    }

    private func make(
        configuration: ConversationListConfiguration,
        actionDelegate: any ConversationListActionDelegate,
        delegate: (any ConversationListViewControllerDelegate)?
    ) -> ConversationListViewController {
        ConversationListViewController(
            configuration: configuration,
            businessInjector: businessInjector,
            appFlavorService: appFlavorService,
            messageDraftStore: messageDraftStore,
            globalGroupCallManager: globalGroupCallManager,
            isRegularSizeClass: isRegularSizeClass,
            isAppInBackground: isAppInBackground,
            startGroupCall: startGroupCall,
            actionDelegate: actionDelegate,
            delegate: delegate
        )
    }
}
