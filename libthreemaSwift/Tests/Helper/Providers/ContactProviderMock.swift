import Foundation
import libthreemaSwift

final class ContactProviderMock: libthreemaSwift.ContactProvider {

    private let identities: Set<LibthreemaThreemaID>
    private let contacts: [LibthreemaContact]

    init(identities: Set<LibthreemaThreemaID>, contacts: [LibthreemaContact]) {
        self.identities = identities
        self.contacts = contacts
    }

    func add(contacts: [libthreemaSwift.Contact]) throws {
        // Not implemented yet
    }

    func addWithProfilePictures(contacts: [libthreemaSwift.ContactWithProfilePictures]) throws {
        // Not implemented yet
    }

    func setContactDefinedProfilePicture(
        identity: LibthreemaThreemaID,
        profilePicture: libthreemaSwift.ProfilePicture?
    ) throws {
        // Not implemented yet
    }

    func setUserDefinedProfilePicture(
        identity: LibthreemaThreemaID,
        profilePicture: libthreemaSwift.ProfilePicture?
    ) throws {
        // Not implemented yet
    }

    func update(updates contacts: [libthreemaSwift.ContactUpdate]) throws {
        // Not implemented yet
    }

    func countExisting(identities: [LibthreemaThreemaID]) throws -> UInt32 {
        throw ProviderError.ContractViolation("Not implemented yet")
    }

    func get(identity: LibthreemaThreemaID) throws -> libthreemaSwift.Contact? {
        throw ProviderError.ContractViolation("Not implemented yet")
    }

    func getIdentities() throws -> Set<LibthreemaThreemaID> {
        self.identities
    }

    func getIterator() throws -> any libthreemaSwift.ContactIterator {
        throw ProviderError.ContractViolation("Not implemented yet")
    }

    func getWithProfilePictures(identity: LibthreemaThreemaID) throws -> libthreemaSwift
        .ContactWithProfilePictures? {
        guard let contact = contacts.first(where: { $0.identity == identity }) else {
            return nil
        }

        return ContactWithProfilePictures(
            contact: contact,
            contactDefinedProfilePicture: nil,
            userDefinedProfilePicture: nil
        )
    }

    func has(identity: LibthreemaThreemaID) throws -> Bool {
        throw ProviderError.ContractViolation("Not implemented yet")
    }

    func isExplicitlyBlocked(identity: LibthreemaThreemaID) throws -> Bool {
        throw ProviderError.ContractViolation("Not implemented yet")
    }
}
