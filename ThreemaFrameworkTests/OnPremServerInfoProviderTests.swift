import FileUtility
import Testing
@testable import ThreemaFramework

// Serialized, because `OnPremConfigFetcher` shares its running fetch task between all instances
@Suite(.serialized)
struct OnPremServerInfoProviderTests {

    init() {
        let appGroupID = "group.ch.threema"

        AppGroup.setGroupID(appGroupID)
        FileUtility.updateSharedInstance(with: FileUtility())
        LicenseStore.shared().onPremConfigURL = "https://threema.ch"
    }

    @Test func doRecovery() async throws {
        let (configDownloaderMock, configVerifierMock, serverInfoProvider) = makeSUT()

        try await serverInfoProvider.doRecovery()

        #expect(configDownloaderMock.downloadDataCalls.count == 1)
        #expect(configDownloaderMock.downloadDataCalls.first! == true, "Recovery Mode must be true")
        #expect(configVerifierMock.verifyCalls.count == 1)
        #expect(configVerifierMock.checkExpirationCalls == [true], "A downloaded OPPF must not be expired")
    }

    @Test func doRecoveryFailedLeavesRecoveryMode() async throws {
        let (configDownloaderMock, configVerifierMock, serverInfoProvider) = makeSUT()
        configVerifierMock.verifyError = OnPremConfigError.badSignature

        await #expect(throws: OnPremConfigError.badSignature) {
            try await serverInfoProvider.doRecovery()
        }

        #expect(configDownloaderMock.downloadDataCalls == [true])
        #expect(
            configDownloaderMock.isRecoveryModeEnabled == false,
            "Recovery Mode must be left after a failed fetch"
        )
    }

    @Test func recoveryDuringFailingRegularFetchLoadsFallback() async throws {
        let (configDownloaderMock, configVerifierMock, serverInfoProvider) = makeSUT()
        // The pinning of the regular download fails and starts the recovery, the regular download only fails once the
        // recovery runs (as `SSLCAHelper` starts it before the download is cancelled)
        let (recoveryStarted, recoveryStartedContinuation) = AsyncStream.makeStream(of: Void.self)
        configDownloaderMock.didEnableRecoveryMode = {
            recoveryStartedContinuation.yield()
        }
        configDownloaderMock.willFinishRegularDownload = {
            for await _ in recoveryStarted {
                break
            }
            throw URLError(.cancelled)
        }

        async let regularFetchError: Error? = withCheckedContinuation { continuation in
            serverInfoProvider.chatServer(ipv6: true) { _, error in
                continuation.resume(returning: error)
            }
        }
        while configDownloaderMock.downloadDataCalls.isEmpty {
            await Task.yield()
        }

        try await serverInfoProvider.doRecovery()

        #expect(await regularFetchError != nil)
        #expect(configDownloaderMock.downloadDataCalls == [false, true], "The recovery must load the fallback")
        #expect(configVerifierMock.verifyCalls.count == 1)
        #expect(
            configDownloaderMock.isRecoveryModeEnabled == false,
            "A successful recovery leaves the recovery mode"
        )
    }

    @Test func chatServer() async throws {
        let (configDownloaderMock, configVerifierMock, serverInfoProvider) = makeSUT()

        await withCheckedContinuation { continuation in
            serverInfoProvider.chatServer(ipv6: true) { _, _ in
                continuation.resume()
            }
        }

        #expect(configDownloaderMock.downloadDataCalls.count == 1)
        #expect(configDownloaderMock.downloadDataCalls.first! == false, "Recovery Mode must be false")
        #expect(configVerifierMock.verifyCalls.count == 1)
    }

    @Test func domains() async throws {
        let (configDownloaderMock, configVerifierMock, serverInfoProvider) = makeSUT()

        let domainsCount = await withCheckedContinuation { continuation in
            serverInfoProvider.domains { domains, _ in
                continuation.resume(returning: domains?.count)
            }
        }

        #expect(domainsCount == 4)
        #expect(configDownloaderMock.downloadDataCalls.isEmpty)
        #expect(configVerifierMock.verifyCalls.count == 1)
        #expect(configVerifierMock.checkExpirationCalls == [false], "The cached OPPF may be expired")
    }

    private func makeSUT() -> (OnPremConfigDownloaderMock, OnPremConfigVerifierMock, OnPremServerInfoProvider) {
        let configDownloaderMock = OnPremConfigDownloaderMock()
        let configVerifierMock = OnPremConfigVerifierMock()

        let serverInfoProvider = OnPremServerInfoProvider(
            configDownloader: configDownloaderMock,
            configVerifier: configVerifierMock
        )

        return (configDownloaderMock, configVerifierMock, serverInfoProvider)
    }
}
