import CocoaLumberjackSwift
import CoreData
import Foundation
import Keychain
import ThreemaFramework
import ThreemaMacros
import UserNotifications

protocol NotificationManagerProtocol {
    func updateUnreadMessagesCount()
    func updateUnreadMessagesCount(baseMessageObjectID: NSManagedObjectID?)
}

final class NotificationManager: NotificationManagerProtocol {
    
    var firstPushHandled = false
    
    private static var receivedMessageSound: SystemSoundID = 0
    private static var lastReceivedMessageSound = CFTimeInterval(0)

    private let webClientKey = "3mw"
    private let webClientSessionKey = "wcs"
    private let webClientVersionKey = "wcv"
    private let webClientAuthKey = "wca"
    private let availableCheckKey = "alive-check"
    private let pushTestKey = "push-test"
    private let cmdKey = "cmd"
    
    private let businessInjector: BusinessInjectorProtocol
    
    required init(
        businessInjector: BusinessInjectorProtocol
    ) {
        self.businessInjector = businessInjector
        
        // Get sounds ready
        let soundPath = BundleUtil.path(forResource: "received_message", ofType: "caf")
        let baseURL = URL(fileURLWithPath: soundPath!) as CFURL
        AudioServicesCreateSystemSoundID(baseURL, &NotificationManager.receivedMessageSound)
    }
    
    final func updateTabBarBadge(badgeTotalCount: Int) {
        Task { @MainActor in
            SharedAppProvider.appCoordinator?.updateConversationsBadge(badgeTotalCount)
            do {
                try await UNUserNotificationCenter.current().setBadgeCount(badgeTotalCount)
            }
            catch {
                DDLogError("[NotificationManager] Failed to set badge count to \(badgeTotalCount) with error: \(error)")
            }
        }
    }

    /// Update badge with unread messages count.
    final func updateUnreadMessagesCount() {
        updateUnreadMessagesCount(baseMessageObjectID: nil)
    }

    /// Update badge with unread messages count.
    /// - Parameter baseMessageObjectID: Recalculate unread messages count for the conversation of this message
    final func updateUnreadMessagesCount(baseMessageObjectID: NSManagedObjectID?) {
        // Calc and update unread messages badge in background
        Task {
            await businessInjector.runInBackground { backgroundBusinessInjector in
                let badgeTotalCount = await backgroundBusinessInjector.entityManager.perform {
                    let unreadMessages = backgroundBusinessInjector.unreadMessages
                    var totalCount = 0

                    if let baseMessageObjectID,
                       let localBaseMessage = backgroundBusinessInjector.entityManager.entityFetcher
                       .existingObject(with: baseMessageObjectID) as? BaseMessageEntity {
                        totalCount = unreadMessages
                            .totalCount(doCalcUnreadMessagesCountOf: [localBaseMessage.conversation])
                    }
                    else {
                        totalCount = unreadMessages.totalCount()
                    }

                    return totalCount
                }

                await MainActor.run {
                    NotificationCenter.default.post(
                        name: NSNotification.Name(rawValue: kNotificationMessagesCountChanged),
                        object: nil,
                        userInfo: [kKeyUnread: badgeTotalCount]
                    )
                }

                self.updateTabBarBadge(badgeTotalCount: badgeTotalCount)
            }
        }
    }

    // This does not necessarily operate on the original push payload from the server (nor its decrypted version)
    func handleThreemaNotification(
        payload: [AnyHashable: Any],
        receivedWhileRunning: Bool,
        notification: UNNotification? = nil,
        withCompletionHandler completionHandler: ((_ options: UNNotificationPresentationOptions) -> Void)? = nil
    ) {
        if let webPayload = payload[webClientKey] as? [AnyHashable: Any] {
            handleWebClientNotification(webPayload: webPayload, withCompletionHandler: completionHandler)
        }
        else {
            DDLogVerbose("[Push] remote notification: \(payload), while running: \(receivedWhileRunning)")
            
            guard let threemaPayload = PushPayloadDecryptor
                .decryptPushPayload(payload[ThreemaPushNotificationDictionary.key.rawValue] as? [AnyHashable: Any])
            else {
                DDLogError("[Push] Missing information to handle notification")
                completionHandler?([])
                return
            }
            
            if !receivedWhileRunning {
                if let from = threemaPayload["from"] as? String,
                   let contact = businessInjector.entityManager.entityFetcher.contactEntity(for: from),
                   let cmd = threemaPayload["cmd"] as? String {
                    var info: [AnyHashable: Any]?
                    if cmd == "newmsg" || cmd == "missedcall" {
                        // New message push - switch to appropriate conversation
                        info = [
                            kKeyContact: contact,
                            kKeyForceCompose: true,
                        ] as [String: Any]
                    }
                    else if cmd == "newgroupmsg" {
                        // Try to find an appropriate group - if there is only one conversation in which
                        // the sender is a member, then it must be the right one. If there are more we cannot know.
                        // In the regular case we get the groupID and groupCreator anyways
                        if let groupIDString = threemaPayload["groupId"] as? String,
                           let groupID = Data(base64Encoded: groupIDString),
                           let groupCreator = threemaPayload["groupCreator"] as? String,
                           let conversation = businessInjector.entityManager.entityFetcher.groupConversationEntity(
                               for: groupID,
                               creatorID: groupCreator, myIdentity: businessInjector.myIdentityStore.identity
                           ) {
                            info = [
                                kKeyConversation: conversation,
                                kKeyForceCompose: true,
                            ] as [String: Any]
                        }
                        else {
                            if let groups = businessInjector.entityManager.entityFetcher
                                .conversationEntities(for: contact),
                                groups.count == 1 {
                                info = [
                                    kKeyConversation: groups.first!,
                                    kKeyForceCompose: true,
                                ] as [String: Any]
                            }
                            else {
                                DDLogError(
                                    "We do not have a groupID in this notification, don't attempt to guess the correct chat and do nothing instead"
                                )
                            }
                        }
                    }
                    
                    if var info {
                        let conversation = info[kKeyConversation] as? ConversationEntity
                            ?? businessInjector.entityManager.entityFetcher.conversationEntity(for: from)
                        if let reactedMessage = reactedMessage(for: threemaPayload, in: conversation) {
                            info[kKeyMessage] = reactedMessage
                            info[kKeyMessageMarking] = ShowConversationInformation.MessageMarking.highlight
                        }

                        DispatchQueue.main.async {
                            if !self.firstPushHandled {
                                NotificationCenter.default.post(
                                    name: NSNotification.Name(rawValue: kNotificationShowConversation),
                                    object: nil,
                                    userInfo: info
                                )
                                self.firstPushHandled = true
                            }
                        }
                    }
                    else {
                        DDLogError("Could not open chat from notification due to an unknown error.")
                    }
                }
                else if let cmd = threemaPayload["cmd"] as? String,
                        cmd == "microphonePermissionError" {
                    RecordPermission.requestPermission { granted in
                        if !granted {
                            DispatchQueue.main.async {
                                // No access to microphone, stop call
                                guard let rootVC = SharedAppProvider.keyWindow?.rootViewController else {
                                    return
                                }
                                
                                UIAlertTemplate.showOpenSettingsAlert(
                                    owner: rootVC,
                                    noAccessAlertType: .microphone
                                )
                            }
                        }
                    }
                }
                completionHandler?([])
            }
            else if let availableCheck = threemaPayload[availableCheckKey] as? Bool,
                    availableCheck {
                completionHandler?([])
            }
            else if let pushTestCheck = threemaPayload[pushTestKey] as? Bool,
                    pushTestCheck {
                completionHandler?([
                    UNNotificationPresentationOptions.list,
                    UNNotificationPresentationOptions.banner,
                    UNNotificationPresentationOptions.badge,
                    UNNotificationPresentationOptions.sound,
                ])
            }
            else if let key = payload["key"] as? String,
                    key == "safe-backup-notification",
                    let notification,
                    let currentTopViewController = MainActor.assumeIsolated({
                        SharedAppProvider.currentTopViewController
                    }) {
                UIAlertTemplate.showOKAlert(
                    owner: currentTopViewController,
                    title: notification.request.content.title,
                    message: notification.request.content.body,
                    actionOk: nil
                )
                completionHandler?([])
            }
            else if let cmd = threemaPayload[cmdKey] as? String,
                    cmd == "error" || cmd == "microphonePermissionError" {
                completionHandler?([
                    UNNotificationPresentationOptions.list,
                    UNNotificationPresentationOptions.banner,
                    UNNotificationPresentationOptions.badge,
                    UNNotificationPresentationOptions.sound,
                ])
            }
            else {
                completionHandler?([])
            }
        }
    }
    
    func playReceivedMessageSound() {
        let curTime = CACurrentMediaTime()
        
        // play sound only twice per second
        if curTime - NotificationManager.lastReceivedMessageSound > 0.5 {
            if UserSettings.shared().inAppSounds,
               UserSettings.shared().inAppVibrate {
                AudioServicesPlayAlertSound(NotificationManager.receivedMessageSound)
            }
            else if UserSettings.shared().inAppSounds {
                AudioServicesPlaySystemSound(NotificationManager.receivedMessageSound)
            }
            else if UserSettings.shared().inAppVibrate {
                AudioServicesPlayAlertSound(kSystemSoundID_Vibrate)
            }
        }
        NotificationManager.lastReceivedMessageSound = curTime
    }
}

extension NotificationManager {
    final class func showNoAccessToDatabaseNotification(completionHandler: @escaping () -> Void) {
        let title = #localize("new_message_no_access_title")
        let message = String.localizedStringWithFormat(
            #localize("new_message_no_access_message"),
            TargetManager.appName
        )
        ThreemaUtilityObjC.sendErrorLocalNotification(title, body: message, userInfo: nil) {
            if SharedAppProvider.isAppActive {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    completionHandler()
                }
            }
            else {
                completionHandler()
            }
        }
    }
    
    /// Fire a local notification when microphone permission is not set or denied
    /// - Parameter entityManager: EntityManager to load the unread messages count
    final class func sendMicrophonePermissionErrorLocalNotification(entityManager: EntityManager) {
        ThreemaUtility.sendMicrophonePermissionErrorLocalNotification(entityManager: entityManager)
    }
}

extension NotificationManager {
    static func showThreemaWebError(title: String, body: String) {
        guard UIApplication.shared.applicationState != .active else {
            if let currentTopViewController = MainActor.assumeIsolated({
                SharedAppProvider.currentTopViewController
            }) {
                UIAlertTemplate.showOKAlert(
                    owner: currentTopViewController,
                    title: title,
                    message: body,
                    actionOk: nil
                )
            }
            
            return
        }
        let notification = UNMutableNotificationContent()
        notification.title = title
        notification.body = body
        
        if UserSettings.shared().pushSound != "none" {
            notification
                .sound =
                UNNotificationSound(named: UNNotificationSoundName(rawValue: "\(UserSettings.shared().pushSound!).caf"))
        }
        
        let request = UNNotificationRequest(identifier: "ThreemaWebError", content: notification, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    /// Own message the notification about a reaction refers to, so the chat opens scrolled to it
    private func reactedMessage(
        for threemaPayload: [AnyHashable: Any],
        in conversation: ConversationEntity?
    ) -> BaseMessageEntity? {
        guard let reactedMessageID = threemaPayload[UserNotificationContent.reactedMessageIDKey] as? String,
              let conversation
        else {
            return nil
        }

        return businessInjector.entityManager.entityFetcher.message(
            with: reactedMessageID.decodeHex(),
            in: conversation,
            isOwn: true
        )
    }

    private func handleWebClientNotification(
        webPayload: [AnyHashable: Any],
        withCompletionHandler completionHandler: ((_ options: UNNotificationPresentationOptions) -> Void)? = nil
    ) {
        var currentSession: WebClientSessionEntity?
        
        if let hash = webPayload[webClientSessionKey] as? String {
            currentSession = WebClientSessionStore.shared.webClientSessionForHash(hash)
        }
        
        guard let currentSession else {
            DDLogNotice("[ThreemaWeb] Unknown session try to connect; Session blocked")
            completionHandler?([])
            return
        }
        
        let protocolVersion = webPayload[webClientVersionKey] as? Int
        
        guard let protocolVersion,
              let sessionVersion = currentSession.version,
              sessionVersion.intValue >= protocolVersion else {
            NotificationManager.showThreemaWebError(
                title: #localize("webClientSession_error_updateApp_title"),
                body: #localize("webClientSession_error_updateApp_message")
            )
            completionHandler?([])
            return
        }
        
        guard !currentSession.selfHosted.boolValue else {
            NotificationManager.showThreemaWebError(
                title: #localize("webClientSession_error_updateServer_title"),
                body: #localize("webClientSession_error_updateServer_message")
            )
            completionHandler?([])
            return
        }
        
        guard sessionVersion.intValue == protocolVersion else {
            NotificationManager.showThreemaWebError(
                title: #localize("webClientSession_error_wrongVersion_title"),
                body: #localize("webClientSession_error_wrongVersion_message")
            )
            completionHandler?([])
            return
        }
        
        WCSessionManager.shared.connect(
            authToken: nil,
            wca: webPayload[webClientAuthKey] as? String,
            webClientSession: currentSession
        )

        let dirtyObjectManager = PersistenceManager(
            appGroupID: AppGroup.groupID(),
            userDefaults: AppGroup.userDefaults(),
            remoteSecretManager: RemoteSecretProvider.remoteSecretManager
        ).dirtyObjectManager
        dirtyObjectManager.refreshDirtyObjects(reset: false)

        completionHandler?([])
    }
}
