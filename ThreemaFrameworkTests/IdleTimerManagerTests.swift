import Testing
@testable import ThreemaFramework

@Suite("IdleTimerManager")
@MainActor
struct IdleTimerManagerTests {

    @Test("The screen stays on while any claim is held")
    func screenStaysOnWhileClaimed() {
        let applied = AppliedValues()
        let sut = makeConnectedManager(applied)

        let backup = sut.claim(for: "backup")
        let groupCall = sut.claim(for: "group call")
        sut.release(groupCall)

        #expect(sut.isScreenKeptOn)
        #expect(applied.values.last == true)

        sut.release(backup)

        #expect(!sut.isScreenKeptOn)
        #expect(applied.values.last == false)
    }

    @Test("Releasing a claim twice does not end another claim")
    func releasingTwiceKeepsOtherClaims() {
        let applied = AppliedValues()
        let sut = makeConnectedManager(applied)

        let backup = sut.claim(for: "backup")
        let groupCall = sut.claim(for: "group call")
        sut.release(groupCall)
        sut.release(groupCall)

        #expect(sut.isScreenKeptOn)
        #expect(applied.values.last == true)

        sut.release(backup)
    }

    @Test("Connecting applies the claims taken before")
    func connectingAppliesEarlierClaims() {
        let applied = AppliedValues()
        let sut = IdleTimerManager()

        let backup = sut.claim(for: "backup")
        sut.connect { applied.values.append($0) }

        #expect(applied.values == [true])

        sut.release(backup)

        #expect(applied.values == [true, false])
    }

    @Test("Without a claim the screen can lock")
    func noClaimLetsScreenLock() {
        let applied = AppliedValues()
        let sut = makeConnectedManager(applied)

        #expect(!sut.isScreenKeptOn)
        #expect(applied.values == [false])
    }

    // MARK: - Private methods

    @MainActor
    private final class AppliedValues {
        var values: [Bool] = []
    }

    private func makeConnectedManager(_ applied: AppliedValues) -> IdleTimerManager {
        let sut = IdleTimerManager()
        sut.connect { applied.values.append($0) }
        return sut
    }
}
