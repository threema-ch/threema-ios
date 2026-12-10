import ThreemaFramework
import UIKit

enum ConversationListLayout {

    struct SwipeActionsProviders {
        let leading: (ConversationEntity) -> UISwipeActionsConfiguration?
        let trailing: (ConversationEntity) -> UISwipeActionsConfiguration?
        let conversationForIndexPath: (IndexPath) -> ConversationEntity?
    }

    static func make(
        _ providers: SwipeActionsProviders,
        showsFooter: Bool = false
    ) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { _, layoutEnvironment in
            var config = UICollectionLayoutListConfiguration(appearance: .plain)

            config.leadingSwipeActionsConfigurationProvider = { indexPath in
                guard let conversation = providers.conversationForIndexPath(indexPath) else {
                    return nil
                }
                return providers.leading(conversation)
            }

            config.trailingSwipeActionsConfigurationProvider = { indexPath in
                guard let conversation = providers.conversationForIndexPath(indexPath) else {
                    return nil
                }
                return providers.trailing(conversation)
            }

            let section = NSCollectionLayoutSection.list(using: config, layoutEnvironment: layoutEnvironment)

            if showsFooter {
                let footer = NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: NSCollectionLayoutSize(
                        widthDimension: .fractionalWidth(1.0),
                        heightDimension: .estimated(44)
                    ),
                    elementKind: UICollectionView.elementKindSectionFooter,
                    alignment: .bottom
                )
                footer.pinToVisibleBounds = false
                section.boundarySupplementaryItems = [footer]
            }

            return section
        }
    }
}
