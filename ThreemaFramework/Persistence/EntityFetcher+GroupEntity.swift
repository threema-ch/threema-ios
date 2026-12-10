import CocoaLumberjackSwift
import Foundation
import ThreemaEssentials

extension EntityFetcher {
    
    public func groupEntity(for groupIdentity: GroupIdentity, myIdentity: String) -> GroupEntity? {
        fetchEntity(
            entityName: "Group",
            predicate: .groupWith(
                creator: groupIdentity.creator.rawValue == myIdentity ? nil : groupIdentity.creator.rawValue,
                id: groupIdentity.id
            )
        )
    }
    
    public func groupEntity(for groupID: Data) -> GroupEntity? {
        fetchEntity(
            entityName: "Group",
            predicate: .groupWith(creator: nil, id: groupID)
        )
    }
    
    public func groupEntities(for groupID: Data) -> [GroupEntity]? {
        fetchEntities(entityName: "Group", predicate: .groupWithID(groupID))
    }

    /// Fetches `Group.groupId` and `Group.groupCreator` as `GroupIdentity` using deterministic ordering with
    /// pagination.
    ///
    /// Results are distinct identities and sorted by `Group.groupId` and `GroupCreator` to ensure
    /// stable and reproducible ordering across calls, which is required for correct batching behavior.
    ///
    /// - Parameters:
    ///   - myIdentity: Threema Identity of the user, identity for created groups of the user.
    ///   - offset: The number of initial entities to skip. Used for pagination.
    ///   - limit: The maximum number of entities to return. A value of `0` means no limit.
    /// - Returns: An array of `GroupIdentity`  strings.
    func groupIdentities(myIdentity: ThreemaIdentity, offset: Int, limit: Int) throws -> [GroupIdentity] {
        let fieldGroupID = self.managedObjectContext.fieldName(groupEntity: .groupID)
        let fieldGroupCreator = self.managedObjectContext.fieldName(groupEntity: .groupCreator)

        let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: GroupEntity.name)
        fetchRequest.propertiesToFetch = [fieldGroupID, fieldGroupCreator]
        fetchRequest.returnsDistinctResults = true
        fetchRequest.resultType = .dictionaryResultType
        fetchRequest.sortDescriptors = [
            NSSortDescriptor(key: fieldGroupID, ascending: true),
            NSSortDescriptor(key: fieldGroupCreator, ascending: true),
        ]
        fetchRequest.fetchOffset = offset
        fetchRequest.fetchLimit = limit

        return try managedObjectContext.performAndWait {
            let result = try fetchRequest.execute() as? [[String: Any]] ?? []
            return try result.compactMap {
                guard let groupID = $0[fieldGroupID] as? Data else {
                    return nil
                }

                let groupCreator =
                    if let rawValue = $0[fieldGroupCreator] as? String {
                        try ThreemaIdentity(identity: rawValue)
                    }
                    else {
                        myIdentity
                    }

                return GroupIdentity(
                    id: groupID,
                    creator: groupCreator
                )
            }
        }
    }

    @objc public func groupEntity(for conversationEntity: ConversationEntity) -> GroupEntity? {
        guard conversationEntity.isGroup, let groupID = conversationEntity.groupID else {
            return nil
        }
        return fetchEntity(
            entityName: "Group",
            predicate: .groupWith(creator: conversationEntity.contact?.identity, id: groupID)
        )
    }
    
    /// All groups
    /// - Returns: An array of all group entities
    public func allGroupEntities() -> [GroupEntity]? {
        fetchEntities(entityName: "Group")
    }

    /// All active groups (i.e. not marked as (force) left)
    /// - Returns: An array of group entities for all active groups
    public func activeGroupEntities() -> [GroupEntity]? {
        fetchEntities(entityName: "Group", predicate: .groupIsActive)
    }

    /// Fetches a `GroupEntity` with an `NSManagedObjectID`
    /// - Returns: Optional `GroupEntity`
    public func groupEntity(with objectID: NSManagedObjectID) -> GroupEntity? {
        var result: GroupEntity?
        do {
            result = try managedObjectContext.existingObject(with: objectID) as? GroupEntity
        }
        catch {
            DDLogError("[EntityFetcher] Failed to fetch GroupEntity with id: \(objectID). Error: \(error)")
        }
        return result
    }
}
