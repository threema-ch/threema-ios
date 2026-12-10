struct ConversationListConfiguration {

    enum EmptyBehavior {
        case none
        case closeWhenEmpty
    }

    let archived: Bool
    let hidePrivateChats: Bool
    let emptyBehavior: EmptyBehavior

    static func active(
        hidePrivateChats: Bool
    ) -> Self {
        Self(
            archived: false,
            hidePrivateChats: hidePrivateChats,
            emptyBehavior: .none
        )
    }

    static func archived(
        hidePrivateChats: Bool
    ) -> Self {
        Self(
            archived: true,
            hidePrivateChats: hidePrivateChats,
            emptyBehavior: .closeWhenEmpty
        )
    }
}
