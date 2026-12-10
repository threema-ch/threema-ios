import libthreemaSwift

final class DistributionListProvider: libthreemaSwift.DistributionListProvider {

    func add(distributionLists: [libthreemaSwift.DistributionList]) throws {
        // Distribution list are not supported in iOS
    }

    func get(id: LibthreemaDistributionListID) throws -> libthreemaSwift.DistributionList? {
        // Distribution list are not supported in iOS
        nil
    }
    
    // swiftformat:disable:next acronyms
    func getIds() throws -> Set<LibthreemaDistributionListID> {
        // Distribution list are not supported in iOS
        []
    }

    func getIterator() throws -> any libthreemaSwift.DistributionListIterator {
        DistributionListIterator()
    }

    private final class DistributionListIterator: libthreemaSwift.DistributionListIterator, @unchecked Sendable {
        func next() throws -> [libthreemaSwift.DistributionList]? {
            // Distribution list are not supported in iOS
            nil
        }
    }
}
