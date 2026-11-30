import Foundation
@testable import ThreemaFramework

final class OnPremConfigDownloaderMock: @unchecked Sendable, OnPremConfigDownloaderProtocol {
    private(set) var downloadDataCalls = [Bool]()

    private(set) var isRecoveryModeEnabled = false

    /// Called when the recovery mode is turned on
    var didEnableRecoveryMode: (@Sendable () -> Void)?

    /// Called by a download outside of the recovery mode before it returns, e.g. to let it fail
    var willFinishRegularDownload: (@Sendable () async throws -> Void)?

    func enableRecoveryMode(_ value: Bool) async {
        isRecoveryModeEnabled = value
        if value {
            didEnableRecoveryMode?()
        }
    }

    func downloadData() async throws -> (oppfData: Data, response: URLResponse) {
        let isRecoveryModeEnabled = isRecoveryModeEnabled
        downloadDataCalls.append(isRecoveryModeEnabled)

        if !isRecoveryModeEnabled {
            try await willFinishRegularDownload?()
        }

        return (
            Data(),
            HTTPURLResponse(
                url: URL(string: "https://threema.com")!,
                mimeType: nil,
                expectedContentLength: 0,
                textEncodingName: nil
            )
        )
    }
}
