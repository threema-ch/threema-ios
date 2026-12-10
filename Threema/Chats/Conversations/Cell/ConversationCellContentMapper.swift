import GroupCalls
import ThreemaFramework
import ThreemaMacros
import UIKit

/// Provided by the data source, which observes group calls.
enum GroupCallCellState: Hashable {
    case active(isJoined: Bool)
}

// MARK: - Content configuration

struct ConversationCellContentConfiguration: UIContentConfiguration {

    let objectID: NSManagedObjectID
    let profilePicture: ProfilePictureImageView.Info
    let name: NSAttributedString
    let preview: NSAttributedString?
    let date: String?
    let displayStateImage: UIImage?
    /// Compared instead of `displayStateImage`, which is a new instance on every mapping
    let displayStateToken: String?
    let badgeCount: Int
    let isPinned: Bool
    let isTyping: Bool
    let dndImage: UIImage?
    /// Compared instead of `dndImage`, which is a new instance on every mapping
    let dndToken: String?
    let groupCall: GroupCallCellState?
    let isPrivate: Bool
    let accessibilityLabel: String

    /// Set by the cell registration
    var onGroupCallTap: (() -> Void)?

    func makeContentView() -> UIView & UIContentView {
        ConversationCellContentView(configuration: self)
    }

    func updated(for state: UIConfigurationState) -> Self {
        self
    }
}

// MARK: - Mapper

/// Must be called on the queue of the conversation's managed object context.
enum ConversationCellContentMapper {

    static func make(
        from conversation: ConversationEntity,
        businessInjector: any BusinessInjectorProtocol,
        messageDraftStore: any MessageDraftStoreProtocol,
        groupCall: GroupCallCellState? = nil
    ) -> ConversationCellContentConfiguration {
        let group = conversation.isGroup ? businessInjector.groupManager.getGroup(conversation: conversation) : nil
        let contact = group == nil ? conversation.contact.map { Contact(contactEntity: $0) } : nil
        let pushSetting = makePushSetting(group: group, contact: contact, businessInjector: businessInjector)

        let profilePicture = makeProfilePictureInfo(from: conversation, group: group, contact: contact)
        let name = makeName(group: group, contact: contact)
        let (preview, date) = makePreviewAndDate(
            from: conversation,
            businessInjector: businessInjector,
            messageDraftStore: messageDraftStore
        )
        let (displayStateImage, displayStateToken) = makeDisplayStateImage(from: conversation, group: group)
        let badgeCount = conversation.unreadMessageCount.intValue
        let isPinned = conversation.conversationVisibility == .pinned
        let isTyping = makeTypingState(from: conversation)
        let (dndImage, dndToken) = makeDndImage(from: pushSetting)
        let isPrivate = conversation.conversationCategory == .private
        let accessibilityLabel = makeAccessibilityLabel(
            from: conversation,
            contact: contact,
            pushSetting: pushSetting,
            name: name,
            badgeCount: badgeCount,
            isPinned: isPinned,
            isPrivate: isPrivate,
            messageDraftStore: messageDraftStore
        )

        return ConversationCellContentConfiguration(
            objectID: conversation.objectID,
            profilePicture: profilePicture,
            name: name,
            preview: preview,
            date: date,
            displayStateImage: displayStateImage,
            displayStateToken: displayStateToken,
            badgeCount: badgeCount,
            isPinned: isPinned,
            isTyping: isTyping,
            dndImage: dndImage,
            dndToken: dndToken,
            groupCall: groupCall,
            isPrivate: isPrivate,
            accessibilityLabel: accessibilityLabel
        )
    }

    // MARK: - Profile Picture

    private static func makeProfilePictureInfo(
        from conversation: ConversationEntity,
        group: Group?,
        contact: Contact?
    ) -> ProfilePictureImageView.Info {
        if let group {
            return .group(group)
        }

        if let distributionList = conversation.distributionList {
            return .distributionList(DistributionList(distributionListEntity: distributionList))
        }

        return .contact(contact)
    }

    // MARK: - Name

    private static func makeName(group: Group?, contact: Contact?) -> NSAttributedString {
        if let group {
            return group.attributedDisplayName
        }

        if let contact {
            return contact.attributedDisplayName
        }

        return NSAttributedString(string: " ")
    }

    // MARK: - Preview & Date

    private static func makePreviewAndDate(
        from conversation: ConversationEntity,
        businessInjector: any BusinessInjectorProtocol,
        messageDraftStore: any MessageDraftStoreProtocol
    ) -> (preview: NSAttributedString?, date: String?) {
        // Neither the draft nor the last message or its date may reveal anything about a private chat
        guard conversation.conversationCategory != .private else {
            return (NSAttributedString(string: #localize("private_chat_label")), nil)
        }

        if let draft = messageDraftStore.previewForDraft(
            for: conversation,
            textStyle: .subheadline,
            tint: .secondaryLabel
        ) {
            let draftPrefixFont = UIFont.systemFont(
                ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize,
                weight: .medium
            )
            let attributedDraftPrefix = NSAttributedString(
                string: "\(#localize("draft")):",
                attributes: [
                    .foregroundColor: UIColor.systemRed,
                    .font: draftPrefixFont
                ]
            )

            let mutableAttributedString = NSMutableAttributedString()
            mutableAttributedString.append(attributedDraftPrefix)
            mutableAttributedString.append(NSAttributedString(string: " "))
            mutableAttributedString.append(draft)

            let date: String? =
                if let lastMessage = conversation.lastMessage {
                    DateFormatter.relativeTimeTodayAndMediumDateOtherwise(for: lastMessage.displayDate)
                }
                else {
                    nil
                }

            return (mutableAttributedString, date)
        }

        guard let lastMessage = conversation.lastMessage else {
            return (nil, nil)
        }

        let date = DateFormatter.relativeTimeTodayAndMediumDateOtherwise(for: lastMessage.displayDate)

        let preview: NSAttributedString? =
            if let previewableMessage = lastMessage as? PreviewableMessage {
                previewableMessage.previewAttributedText(
                    for: PreviewableMessageConfiguration.conversationCell,
                    settingsStore: businessInjector.settingsStore
                )
            }
            else {
                nil
            }

        return (preview, date)
    }

    // MARK: - Display State Image

    private static func makeDisplayStateImage(
        from conversation: ConversationEntity,
        group: Group?
    ) -> (image: UIImage?, token: String?) {
        let displayStateConfig = ConversationCellContentView.Config.displayStateConfiguration

        if conversation.conversationCategory == .private {
            let image = UIImage(
                systemName: "lock.fill",
                withConfiguration: ConversationCellContentView.Config.lockImageConfiguration
            )?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
            return (image, "lock")
        }

        if conversation.isGroup {
            if group?.isNoteGroup == true {
                let image = UIImage(
                    systemName: "note.text",
                    withConfiguration: ConversationCellContentView.Config.noteGroupConfiguration
                )?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
                return (image, "note")
            }

            let image = UIImage(
                systemName: "person.3.fill",
                withConfiguration: displayStateConfig
            )?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
            return (image, "group")
        }

        if conversation.distributionList != nil {
            let image = UIImage(
                systemName: "megaphone.fill",
                withConfiguration: displayStateConfig
            )?.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
            return (image, "distributionList")
        }

        guard let lastMessage = conversation.lastMessage,
              lastMessage.deletedAt == nil else {
            return (nil, nil)
        }

        let image = lastMessage.messageDisplayState.overviewSymbol(
            with: .secondaryLabel,
            ownMessage: lastMessage.isOwnMessage,
            configuration: displayStateConfig
        )
        let token = image == nil
            ? nil
            : "state:\(lastMessage.messageDisplayState):\(lastMessage.isOwnMessage)"
        return (image, token)
    }

    // MARK: - Typing

    private static func makeTypingState(
        from conversation: ConversationEntity
    ) -> Bool {
        guard !conversation.isGroup,
              conversation.conversationCategory != .private else {
            return false
        }
        return conversation.typing.boolValue
    }

    // MARK: - DnD Image

    private static func makeDndImage(from pushSetting: PushSetting?) -> (image: UIImage?, token: String?) {
        guard var pushSetting else {
            return (nil, nil)
        }

        guard let image = pushSetting.imageForEditedPushSetting(
            with: ConversationCellContentView.Config.iconsConfiguration
        ) else {
            return (nil, nil)
        }

        let token = "\(pushSetting.type)-\(pushSetting.muted)-\(pushSetting.mentioned)"
        return (image.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal), token)
    }

    // MARK: - Push Setting

    private static func makePushSetting(
        group: Group?,
        contact: Contact?,
        businessInjector: any BusinessInjectorProtocol
    ) -> PushSetting? {
        if let group {
            group.pushSetting
        }
        else if let contact {
            businessInjector.pushSettingManager.find(forContact: contact.identity)
        }
        else {
            nil
        }
    }

    // MARK: - Accessibility

    private static func makeAccessibilityLabel(
        from conversation: ConversationEntity,
        contact: Contact?,
        pushSetting: PushSetting?,
        name: NSAttributedString,
        badgeCount: Int,
        isPinned: Bool,
        isPrivate: Bool,
        messageDraftStore: any MessageDraftStoreProtocol
    ) -> String {
        var text = "\(name.string). "

        if !conversation.isGroup,
           let label = contact?.workAvailabilityStatus?.accessibilityLabelWithoutText {
            text += "\(label); "
        }

        // A conversation marked as unread has a count of -1
        let isUnread = badgeCount != 0

        if var pushSetting {
            if pushSetting.type == .on, pushSetting.muted {
                text += "\(#localize("notification_sound_header")) \(#localize("doNotDisturb_off")). "
            }
            else if pushSetting.type == .off, !pushSetting.mentioned {
                text += "\(#localize("doNotDisturb_title")) \(#localize("doNotDisturb_on")). "
            }
            else if pushSetting.type == .off, pushSetting.mentioned {
                text += "\(#localize("doNotDisturb_title")) \(#localize("doNotDisturb_on")), \(#localize("doNotDisturb_mention")). "
            }
            else if pushSetting.type == .offPeriod, !pushSetting.mentioned {
                text += "\(#localize("doNotDisturb_title")) \(#localize("doNotDisturb_onPeriod_time")) \(DateFormatter.getFullDate(for: pushSetting.periodOffTillDate)). "
            }
            else if pushSetting.type == .offPeriod, pushSetting.mentioned {
                text += "\(#localize("doNotDisturb_title")) \(#localize("doNotDisturb_onPeriod_time")) \(DateFormatter.getFullDate(for: pushSetting.periodOffTillDate)), \(#localize("doNotDisturb_mention")). "
            }
        }

        if isPrivate {
            text += "\(#localize("private_chat_accessibility")). "
            if isUnread {
                text += "\(#localize("unread")). "
            }
            return text
        }

        if let draft = messageDraftStore.loadDraft(for: conversation)?.string {
            if isUnread {
                text += "\(#localize("unread")). "
            }
            text += "\(#localize("draft")). \(draft). "
            if isPinned {
                text += "\(#localize("pinned_conversation"))."
            }
            return text
        }

        if let lastMessage = conversation.lastMessage as? PreviewableMessage {
            text += "\(DateFormatter.accessibilityRelativeDayTime(lastMessage.displayDate)). "

            if isUnread {
                text += "\(#localize("unread")). "
            }
            if let sender = lastMessage.accessibilityMessageSender {
                text += "\(#localize("from")) \(sender). "
            }
            text += "\(lastMessage.previewText). "
        }

        if isPinned {
            text += "\(#localize("pinned_conversation"))."
        }

        return text
    }
}
