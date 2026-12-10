import CocoaLumberjackSwift
import Foundation
import PromiseKit
import ThreemaFramework

final class IncomingMessageManager: NSObject {
    
    static let inAppNotificationNewMessage = "ThreemaNewMessageReceived"
    static let inAppNotificationNewReaction = "ThreemaNewReactionReceived"
    static let inAppNotificationReactionBodyKey = "body"

    /// Using as main (context) configured manager (will be used when messages are processed in main thread)
    private let pendingUserNotificationManager: PendingUserNotificationManagerProtocol

    /// Using as background (context) configured manager (will be used when messages are processed in background, see:
    /// MessageProcessorDelegate)
    private let backgroundPendingUserNotificationManager: PendingUserNotificationManagerProtocol

    private let businessInjector: BusinessInjectorProtocol
    private let notificationManager: NotificationManager
    /// Puts together the text of in-app banners about reactions
    private let inAppUserNotificationManager: UserNotificationManager

    private lazy var dirtyObjectManager = PersistenceManager(
        appGroupID: AppGroup.groupID(),
        userDefaults: AppGroup.userDefaults(),
        remoteSecretManager: RemoteSecretProvider.remoteSecretManager
    ).dirtyObjectManager

    private var completionHandler: (() -> Void)?
    
    private var isAppActive: Bool {
        SharedAppProvider.isAppActive
    }

    /// - Parameters:
    ///   - pendingUserNotificationManager: Manager for notifications of incoming Threema pushes
    ///   - backgroundPendingUserNotificationManager: Manager for notifications of messages processed in background
    ///   - backgroundBusinessInjector: Business injector of the background context
    ///   - inAppUserNotificationManager: Puts together the text of in-app banners about reactions, must use the
    /// background context of `backgroundBusinessInjector`
    required init(
        pendingUserNotificationManager: PendingUserNotificationManagerProtocol,
        backgroundPendingUserNotificationManager: PendingUserNotificationManagerProtocol,
        backgroundBusinessInjector: BusinessInjectorProtocol,
        inAppUserNotificationManager: UserNotificationManager
    ) {
        self.pendingUserNotificationManager = pendingUserNotificationManager
        self.backgroundPendingUserNotificationManager = backgroundPendingUserNotificationManager
        self.businessInjector = backgroundBusinessInjector
        self.notificationManager = NotificationManager(businessInjector: backgroundBusinessInjector)
        self.inAppUserNotificationManager = inAppUserNotificationManager
        super.init()

        CallTracker.shared.delegate = self
    }
    
    override convenience init() {
        let businessInjector = BusinessInjector.ui
        let backgroundBusinessInjector = BusinessInjector(forBackgroundProcess: true)
        // Shared by the notifications of messages processed in background and the in-app banners about reactions
        let backgroundUserNotificationManager = UserNotificationManager(
            settingsStore: backgroundBusinessInjector.settingsStore,
            userSettings: backgroundBusinessInjector.userSettings,
            myIdentityStore: backgroundBusinessInjector.myIdentityStore,
            pushSettingManager: backgroundBusinessInjector.pushSettingManager,
            contactStore: backgroundBusinessInjector.contactStore,
            groupManager: backgroundBusinessInjector.groupManager,
            entityManager: backgroundBusinessInjector.entityManager,
            isWorkApp: TargetManager.isBusinessApp
        )
        self.init(
            pendingUserNotificationManager: PendingUserNotificationManager(
                userNotificationManager: UserNotificationManager(
                    settingsStore: businessInjector.settingsStore,
                    userSettings: businessInjector.userSettings,
                    myIdentityStore: businessInjector.myIdentityStore,
                    pushSettingManager: businessInjector.pushSettingManager,
                    contactStore: businessInjector.contactStore,
                    groupManager: businessInjector.groupManager,
                    entityManager: businessInjector.entityManager,
                    isWorkApp: TargetManager.isBusinessApp
                ),
                pushSettingManager: businessInjector.pushSettingManager,
                entityManager: businessInjector.entityManager,
                userSettings: businessInjector.userSettings
            ),
            backgroundPendingUserNotificationManager: PendingUserNotificationManager(
                userNotificationManager: backgroundUserNotificationManager,
                pushSettingManager: backgroundBusinessInjector.pushSettingManager,
                entityManager: backgroundBusinessInjector.entityManager,
                userSettings: backgroundBusinessInjector.userSettings
            ),
            backgroundBusinessInjector: backgroundBusinessInjector,
            inAppUserNotificationManager: backgroundUserNotificationManager
        )
    }

    func reloadPendingUserNotificationCache() {
        pendingUserNotificationManager.loadAll()
    }
    
    /// Show notification for incoming Threema push.
    /// - Parameters:
    ///     - threemaDic: Dictionary of threema push
    ///     - completion: Completion block of notification
    func incomingPush(threemaDic: [String: Any], completion: @escaping () -> Void) {
        businessInjector.entityManager.performAndWait {
            guard let threemaPushNotification = try? ThreemaPushNotification(from: threemaDic),
                  let pendingUserNotification = self.pendingUserNotificationManager.pendingUserNotification(
                      for: threemaPushNotification,
                      stage: .initial
                  ) else {

                completion()
                return
            }
            self.completionHandler = completion

            self.show(
                pendingUserNotification: pendingUserNotification,
                pendingUserNotificationManager: self.pendingUserNotificationManager,
                pushSettingManager: self.businessInjector.pushSettingManager,
                groupManager: self.businessInjector.groupManager,
                entityManager: self.businessInjector.entityManager
            )
        }
    }

    /// Show notification for test push (necessary for customer support).
    /// - Parameters:
    ///     - payloadDic: Dictionary of test push (without threema key)
    ///     - completion: Completion block of notification
    func incomingPush(payloadDic: [String: Any], completion: @escaping () -> Void) {
        pendingUserNotificationManager.startTestUserNotification(payload: payloadDic, completion: completion)
    }
    
    /// Show notification for pending user notification is missing on notification center.
    ///
    /// Uses `backgroundPendingUserNotificationManager`, whose context is the one of `businessInjector` this runs in.
    func showIsNotPending() {
        businessInjector.entityManager.performAndWait {
            if let pendingUserNotificationsAreNotPending = self.backgroundPendingUserNotificationManager
                .pendingUserNotificationsAreNotPending() {
                for pendingUserNotification in pendingUserNotificationsAreNotPending {
                    self.show(
                        pendingUserNotification: pendingUserNotification,
                        pendingUserNotificationManager: self.backgroundPendingUserNotificationManager,
                        pushSettingManager: self.businessInjector.pushSettingManager,
                        groupManager: self.businessInjector.groupManager,
                        entityManager: self.businessInjector.entityManager
                    )
                    .done { _ in
                        self.backgroundPendingUserNotificationManager
                            .addAsProcessed(pendingUserNotification: pendingUserNotification)
                    }
                }
            }
        }
    }
    
    // MARK: Private functions

    @discardableResult fileprivate func show(
        pendingUserNotification: PendingUserNotification,
        pendingUserNotificationManager manager: PendingUserNotificationManagerProtocol,
        pushSettingManager: PushSettingManagerProtocol,
        groupManager: GroupManagerProtocol,
        entityManager: EntityManager
    ) -> Guarantee<Bool> {
        Guarantee { seal in
            if !isAppActive {
                manager
                    .startTimedUserNotification(pendingUserNotification: pendingUserNotification)
                    .done(on: .global(), flags: .inheritQoS) { started in
                        if !started {
                            self.notificationManager.updateUnreadMessagesCount()
                        }
                        seal(started)
                    }
            }
            else {
                guard manager.isValid(pendingUserNotification: pendingUserNotification) else {
                    seal(false)
                    return
                }
                
                // A reaction can't show a notification on its own, so its abstract stage marks it as processed
                // already. When it comes in live, its final stage still gets an in-app banner below. Only then, so
                // nothing changes in builds without reaction notifications and nothing but the banner can be reached.
                let isLiveReactionFinalStage = ThreemaEnvironment.enableReactionNotifications
                    && pendingUserNotification.stage == .final
                    && pendingUserNotification.baseMessage.map { $0.deletedAt == nil } == true
                    && pendingUserNotification.abstractMessage?.receivedAfterInitialQueueSend == true
                    && (
                        pendingUserNotification.abstractMessage is ReactionMessage
                            || pendingUserNotification.abstractMessage is GroupReactionMessage
                    )

                guard isLiveReactionFinalStage || !manager.isProcessed(pendingUserNotification: pendingUserNotification)
                else {
                    manager
                        .removeAllTimedUserNotifications(pendingUserNotification: pendingUserNotification)
                    seal(true)
                    return
                }
                
                // For group calls there is no base message, so we need to check the abstract message to find out if we
                // need to play a sound. Paying sound logic should generally be moved to `NotificationBannerHelper`.
                if pendingUserNotification.stage == .abstract,
                   let message = pendingUserNotification.abstractMessage as? GroupCallStartMessage,
                   message.receivedAfterInitialQueueSend,
                   pushSettingManager.canMasterDndSendPush(),
                   let pushSetting = pushSettingManager.pushSetting(for: pendingUserNotification),
                   pushSetting.canSendPush(),
                   !pushSetting.muted {
                    self.notificationManager.playReceivedMessageSound()
                }
                    
                if let message = pendingUserNotification.baseMessage,
                   message.deletedAt == nil,
                   pendingUserNotification.stage == .final,
                   pendingUserNotification.abstractMessage?.receivedAfterInitialQueueSend == true {

                    if pushSettingManager.canMasterDndSendPush() {
                        entityManager.perform {
                            var pushSetting: PushSetting
                            if let group = groupManager.getGroup(conversation: message.conversation) {
                                pushSetting = pushSettingManager.find(forGroup: group.groupIdentity)
                            }
                            else if let contactEntity = message.conversation.contact {
                                pushSetting = pushSettingManager.find(forContact: contactEntity.threemaIdentity)
                            }
                            else {
                                fatalError("No push settings for conversation found")
                            }

                            let isReaction = pendingUserNotification.abstractMessage is ReactionMessage
                                || pendingUserNotification.abstractMessage is GroupReactionMessage

                            // A reaction is about a message of our own, which is why it gets a banner of its own
                            if isReaction {
                                if pushSettingManager.canSendPush(for: message, isReaction: true),
                                   let body = self.inAppUserNotificationManager
                                   .inAppReactionBannerBody(for: pendingUserNotification) {
                                    let messageObjectID = message.objectID

                                    DispatchQueue.main.async {
                                        NotificationCenter.default.post(
                                            name: NSNotification
                                                .Name(rawValue: IncomingMessageManager.inAppNotificationNewReaction),
                                            object: messageObjectID,
                                            userInfo: [IncomingMessageManager.inAppNotificationReactionBodyKey: body]
                                        )
                                    }

                                    if !pushSetting.muted {
                                        self.notificationManager.playReceivedMessageSound()
                                    }
                                }
                            }
                            else if pushSettingManager.canSendPush(for: message) {
                                let messageObjectID = message.objectID

                                DispatchQueue.main.async {
                                    NotificationCenter.default.post(
                                        name: NSNotification
                                            .Name(rawValue: IncomingMessageManager.inAppNotificationNewMessage),
                                        object: messageObjectID,
                                        userInfo: nil
                                    )
                                }

                                if !pushSetting.muted {
                                    self.notificationManager.playReceivedMessageSound()
                                }
                            }
                        }
                    }

                    manager
                        .removeAllTimedUserNotifications(pendingUserNotification: pendingUserNotification)

                    self.notificationManager.updateUnreadMessagesCount()
                    
                    seal(true)
                    return
                }

                // Start timed user notification, will be removed on stage final anyway
                manager
                    .startTimedUserNotification(pendingUserNotification: pendingUserNotification)
                    .done(on: .global(), flags: .inheritQoS) { started in
                        if !started {
                            PendingUserNotificationManager.pendingQueue.sync {
                                self.notificationManager.updateUnreadMessagesCount()
                                seal(false)
                            }
                        }
                    }
            }
        }
    }
}

// MARK: - CallTrackerDelegate

extension IncomingMessageManager: CallTrackerDelegate {
    /// Unarchives the conversation the message was saved in and updates the unread message count if needed.
    func callTracker(didSave savedMessage: CallTracker.SavedSystemMessage) {
        // Not waited for from the main thread: the background context is a child of the main context, its blocks
        // (e.g. of the message processor) can wait for the main thread
        let entityManager = businessInjector.entityManager
        entityManager.perform {
            guard let conversation = entityManager.entityFetcher
                .existingObject(with: savedMessage.conversationObjectID) as? ConversationEntity else {
                DDLogError("[Call:Tracker] [cid=\(savedMessage.callID)]: Conversation of saved system message not found")
                return
            }

            ConversationActions(businessInjector: self.businessInjector).unarchive(conversation)

            if savedMessage.isUnread {
                NotificationManager(businessInjector: self.businessInjector)
                    .updateUnreadMessagesCount(baseMessageObjectID: savedMessage.systemMessageObjectID)
            }
        }
    }
}

// MARK: - MessageProcessorDelegate

extension IncomingMessageManager: MessageProcessorDelegate {
    public func beforeDecode() {
        DDLogNotice("[Threema Web] processIncomingMessage --> connect all running sessions")
        WCSessionManager.shared.connectAllRunningSessions()
    }

    func changedManagedObjectID(_ objectID: NSManagedObjectID) {
        guard !isAppActive else {
            return
        }
        
        dirtyObjectManager.markAsDirty(objectID: objectID) {
            AppGroup.notifySyncNeeded()
        }
    }
    
    func incomingMessageStarted(_ message: AbstractMessage) {
        businessInjector.entityManager.performAndWait {
            if let pendingUserNotification = self.backgroundPendingUserNotificationManager.pendingUserNotification(
                for: message,
                stage: .abstract
            ) {
                self.show(
                    pendingUserNotification: pendingUserNotification,
                    pendingUserNotificationManager: self.backgroundPendingUserNotificationManager,
                    pushSettingManager: self.businessInjector.pushSettingManager,
                    groupManager: self.businessInjector.groupManager,
                    entityManager: self.businessInjector.entityManager
                )
            }
        }
    }
    
    func incomingMessageChanged(_ message: AbstractMessage, baseMessageEntity baseMessageEntityObject: NSObject) {
        guard let baseMessage = baseMessageEntityObject as? BaseMessageEntity else {
            fatalError("Parameter `baseMessageEntityObject` must be type of `BaseMessageEntity`")
        }

        // Read before entering the Core Data block, it must not be read while its queue is occupied
        let isAppActive = isAppActive

        businessInjector.entityManager.performAndWaitSave {
            if let msg = self.businessInjector.entityManager.entityFetcher
                .managedObject(with: baseMessage.objectID) as? BaseMessageEntity {
                if !isAppActive {
                    self.dirtyObjectManager.markAsDirty(objectID: msg.objectID) {
                        AppGroup.notifySyncNeeded()
                    }
                }

                let conversation = msg.conversation
                let totalCount = self.businessInjector.unreadMessages
                    .totalCount(doCalcUnreadMessagesCountOf: [conversation], withPerformBlockAndWait: false)
                self.notificationManager.updateTabBarBadge(badgeTotalCount: totalCount)
                
                if let pendingUserNotification = self.pendingUserNotificationManager.pendingUserNotification(
                    for: message,
                    baseMessage: msg,
                    stage: .base
                ) {
                    self.show(
                        pendingUserNotification: pendingUserNotification,
                        pendingUserNotificationManager: self.backgroundPendingUserNotificationManager,
                        pushSettingManager: self.businessInjector.pushSettingManager,
                        groupManager: self.businessInjector.groupManager,
                        entityManager: self.businessInjector.entityManager
                    )
                }
            }
        }
    }
    
    func incomingMessageFinished(_ message: AbstractMessage) {
        if let pendingUserNotification = pendingUserNotificationManager.pendingUserNotification(
            for: message,
            stage: .final
        ) {
            _ = businessInjector.entityManager.performAndWait {
                self.show(
                    pendingUserNotification: pendingUserNotification,
                    pendingUserNotificationManager: self.backgroundPendingUserNotificationManager,
                    pushSettingManager: self.businessInjector.pushSettingManager,
                    groupManager: self.businessInjector.groupManager,
                    entityManager: self.businessInjector.entityManager
                )
                .done(on: .global(), flags: .inheritQoS) { showed in
                    if showed {
                        self.backgroundPendingUserNotificationManager
                            .addAsProcessed(pendingUserNotification: pendingUserNotification)
                    }
                }
            }
        }
    }

    func readMessage(inConversations: Set<AnyHashable>?) {
        guard let conversations = inConversations as? Set<ConversationEntity> else {
            fatalError("Parameter `inConversations` must be type of `Set<ConversationEntity>`")
        }

        if !conversations.isEmpty {
            businessInjector.unreadMessages.totalCount(doCalcUnreadMessagesCountOf: conversations)
        }

        DispatchQueue.main.async {
            self.notificationManager.updateUnreadMessagesCount()
        }
    }

    func incomingMessageFailed(_ message: BoxedMessage) {
        if let pendingUserNotification = pendingUserNotificationManager.pendingUserNotification(
            for: message,
            stage: .initial
        ) {
            pendingUserNotificationManager.addAsProcessed(pendingUserNotification: pendingUserNotification)
            pendingUserNotificationManager
                .removeAllTimedUserNotifications(pendingUserNotification: pendingUserNotification)
        }
    }
    
    func incomingAbstractMessageFailed(_ message: AbstractMessage) {
        if let pendingUserNotification = pendingUserNotificationManager.pendingUserNotification(
            for: message,
            stage: .abstract
        ) {
            pendingUserNotificationManager.addAsProcessed(pendingUserNotification: pendingUserNotification)
            pendingUserNotificationManager
                .removeAllTimedUserNotifications(pendingUserNotification: pendingUserNotification)
        }
    }
    
    func incomingForwardSecurityMessageWithNoResultFinished(_ message: AbstractMessage) {
        if let pendingUserNotification = pendingUserNotificationManager.pendingUserNotification(
            for: message,
            stage: .abstract
        ) {
            pendingUserNotificationManager.addAsProcessed(pendingUserNotification: pendingUserNotification)
            pendingUserNotificationManager.removeAllTimedUserNotifications(
                pendingUserNotification: pendingUserNotification
            )
        }
        
        // Mark contact & conversation as dirty
        
        guard !isAppActive else {
            // Don't mark anything as dirty if the app is active
            return
        }
        
        businessInjector.entityManager.performAndWait {
            if let contactEntity = self.businessInjector.entityManager.entityFetcher.contactEntity(
                for: message.fromIdentity
            ) {
                self.dirtyObjectManager.markAsDirty(objectID: contactEntity.objectID) {
                    AppGroup.notifySyncNeeded()
                }
            }
            
            if let conversation = self.businessInjector.entityManager.entityFetcher.conversationEntity(
                for: message.fromIdentity
            ) {
                self.dirtyObjectManager.markAsDirty(objectID: conversation.objectID) {
                    AppGroup.notifySyncNeeded()
                }
            }
        }
    }

    public func taskQueueEmpty() {
        if completionHandler != nil {
            DispatchQueue.global().async {
                // Call completionHandler just once, will be set again for new push
                self.completionHandler?()
                self.completionHandler = nil
            }
        }

        // Cancel possible background task for sending message, gives a little time to process delivery receipts.
        // Not while a Threema Web session is running, it needs the whole background window to sync.
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(5)) {
            guard !WCSessionManager.shared.isRunningWCSession() else {
                return
            }

            BackgroundTaskManager.shared.cancelBackgroundTask(key: kAppClosedByUserBackgroundTask)
        }
    }

    public func chatQueueDry() {
        CallTracker.shared.chatQueueDry()
    }
    
    public func reflectionQueueDry() {
        CallTracker.shared.reflectionQueueDry()
    }
    
    public func processTypingIndicator(_ message: TypingIndicatorMessage) {
        TypingIndicatorManager.sharedInstance.setTypingIndicator(for: message.fromIdentity, typing: message.typing)
    }
    
    func processVoIPCall(
        _ message: NSObject,
        identity: String,
        onCompletion: @escaping ((any MessageProcessorDelegate)?) -> Void,
        onError: @escaping (any Error, (any MessageProcessorDelegate)?) -> Void
    ) {
        switch message {
        case let offerMessage as VoIPCallOfferMessage:
            VoIPCallStateManager.shared.incomingCallOffer(
                offer: offerMessage,
                identity: identity
            ) {
                onCompletion(self)
            }
            
        case let answerMessage as VoIPCallAnswerMessage:
            VoIPCallStateManager.shared.incomingCallAnswer(
                answer: answerMessage,
                identity: identity
            ) {
                onCompletion(self)
            }
            
        case let iceCandidatesMessage as VoIPCallIceCandidatesMessage:
            VoIPCallStateManager.shared.incomingIceCandidates(
                candidates: iceCandidatesMessage,
                identity: identity
            ) {
                onCompletion(self)
            }
            
        case let hangupMessage as VoIPCallHangupMessage:
            VoIPCallStateManager.shared.incomingCallHangup(hangup: hangupMessage)
            onCompletion(self)
            
        case let ringingMessage as VoIPCallRingingMessage:
            VoIPCallStateManager.shared.incomingCallRinging(ringing: ringingMessage)
            onCompletion(self)
            
        default:
            DDLogError("Message couldn't process as VoIP call.")
            onCompletion(self) // Discard message
        }
    }
}
