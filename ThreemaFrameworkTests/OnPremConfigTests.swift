// swiftformat:disable acronyms

import XCTest

@testable import ThreemaFramework

final class OnPremConfigTests: XCTestCase {

    static let publicKeys = ["jae1lgwR3W7YyKiGQlsbdqObG13FR1EvjVci2aDNIi8="]
    // Use the secret key below to regenerate the test OPPF data
    static let secretKey = "ezDKBie96Hnu39gpM2iiIYwfE6cRXzON32K/KbLusYk="
    
    // Wrong key that is not trusted
    static let wrongPublicKeys = ["3z1cAHQRAkeY+NJg3/st5DGUdEXICcvRWeMT4y5l0CQ="]
    
    // An OPPF that is valid, unexpired and has a good signature
    static let goodOppf = """
        {
            "license": {
                "expires": "2099-12-31",
                "count": 100,
                "id": "DUMMY-00000001"
            },
            "blob": {
                "uploadUrl": "https://blob.threemaonprem.initrode.com/blob/upload",
                "downloadUrl": "https://blob-{blobIdPrefix}.threemaonprem.initrode.com/blob/{blobId}",
                "doneUrl": "https://blob-{blobIdPrefix}.threemaonprem.initrode.com/blob/{blobId}/done"
            },
            "chat": {
                "hostname": "chat.threemaonprem.initrode.com",
                "publicKey": "r9utIHN9ngo21q9OlZcotsQu1f2HwAW2Wi+u6Psp4Wc=",
                "ports": [
                    5222,
                    443
                ]
            },
            "work": {"url": "https://work.threemaonprem.initrode.com/"},
            "signatureKey": "jae1lgwR3W7YyKiGQlsbdqObG13FR1EvjVci2aDNIi8=",
            "safe": {"url": "https://safe.threemaonprem.initrode.com/"},
            "refresh": 86400,
            "avatar": {"url": "https://avatar.threemaonprem.initrode.com/"},
            "mediator": {
                "blob": {
                    "uploadUrl": "https://mediator.threemaonprem.initrode.com/blob/upload",
                    "downloadUrl": "https://mediator.threemaonprem.initrode.com/blob/{blobId}",
                    "doneUrl": "https://mediator.threemaonprem.initrode.com/blob/{blobId}/done"
                },
                "url": "https://mediator.threemaonprem.initrode.com/"
            },
            "version": "1.0",
            "directory": {"url": "https://dir.threemaonprem.initrode.com/directory"}
        }
        oq6Z5le4wVmThTQTx2IMPJ+CsvSATFsfGQEbYJD0nfZTPDUKpwWk8VfLShX7cT2HLwWyWp9CY8d/pDn/9Vs3Ag==
        """
    
    // An OPPF that is expired but has a good signature
    static let expiredOppf = """
        {
            "license": {
                "expires": "2020-12-31",
                "count": 100,
                "id": "DUMMY-00000001"
            },
            "blob": {
                "uploadUrl": "https://blob.threemaonprem.initrode.com/blob/upload",
                "downloadUrl": "https://blob-{blobIdPrefix}.threemaonprem.initrode.com/blob/{blobId}",
                "doneUrl": "https://blob-{blobIdPrefix}.threemaonprem.initrode.com/blob/{blobId}/done"
            },
            "chat": {
                "hostname": "chat.threemaonprem.initrode.com",
                "publicKey": "r9utIHN9ngo21q9OlZcotsQu1f2HwAW2Wi+u6Psp4Wc=",
                "ports": [
                    5222,
                    443
                ]
            },
            "work": {"url": "https://work.threemaonprem.initrode.com/"},
            "signatureKey": "jae1lgwR3W7YyKiGQlsbdqObG13FR1EvjVci2aDNIi8=",
            "safe": {"url": "https://safe.threemaonprem.initrode.com/"},
            "refresh": 86400,
            "avatar": {"url": "https://avatar.threemaonprem.initrode.com/"},
            "mediator": {
                "blob": {
                    "uploadUrl": "https://mediator.threemaonprem.initrode.com/blob/upload",
                    "downloadUrl": "https://mediator.threemaonprem.initrode.com/blob/{blobId}",
                    "doneUrl": "https://mediator.threemaonprem.initrode.com/blob/{blobId}/done"
                },
                "url": "https://mediator.threemaonprem.initrode.com/"
            },
            "version": "1.0",
            "directory": {"url": "https://dir.threemaonprem.initrode.com/directory"}
        }
        oo0gLBRSi7148KbPqF9KkVL2KLzNIOzvEuoGQ2otlT0gk6d/b/gxYAWyoKHj78YtkwY/2OS/pT1pH/GVqZ02DQ==
        """
    
    static var config: OnPremConfig?
    
    override class func setUp() {
        let verifier = OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.publicKeys)
        do {
            config = try verifier.verify(oppfData: OnPremConfigTests.goodOppf, checkExpiration: true)
        }
        catch {
            print("setUp error: \(error)")
        }
    }

    func testVerifyVersion() throws {
        XCTAssertEqual("1.0", OnPremConfigTests.config!.version)
    }
    
    func testVerifyBad() throws {
        // Create a damaged signature by flipping a character
        let badOppf = OnPremConfigTests.goodOppf.replacingOccurrences(of: "initrode", with: "inytrode")
        
        let verifier = OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.publicKeys)
        XCTAssertThrowsError(try verifier.verify(oppfData: badOppf, checkExpiration: true)) { error in
            XCTAssertEqual(error as! OnPremConfigError, OnPremConfigError.badSignature)
        }
    }
    
    func testVerifyUntrustedKey() throws {
        let verifier = OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.wrongPublicKeys)
        XCTAssertThrowsError(try verifier.verify(oppfData: OnPremConfigTests.goodOppf, checkExpiration: true))
    }
    
    func testRefresh() {
        XCTAssertEqual(OnPremConfigTests.config!.refresh, 86400)
    }
    
    func testExpiration() {
        let verifier = OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.publicKeys)
        XCTAssertThrowsError(
            try verifier.verify(oppfData: OnPremConfigTests.expiredOppf, checkExpiration: true)
        ) { error in
            XCTAssertEqual(error as! OnPremConfigError, OnPremConfigError.licenseExpired)
        }
    }
    
    func testExpirationNotChecked() throws {
        let verifier = OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.publicKeys)

        let config = try verifier.verify(oppfData: OnPremConfigTests.expiredOppf, checkExpiration: false)

        XCTAssertEqual(config.chat.hostname, "chat.threemaonprem.initrode.com")
    }

    func testExpirationNotCheckedStillVerifiesSignature() {
        let badOppf = OnPremConfigTests.expiredOppf.replacingOccurrences(of: "initrode", with: "inytrode")

        let verifier = OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.publicKeys)
        XCTAssertThrowsError(try verifier.verify(oppfData: badOppf, checkExpiration: false)) { error in
            XCTAssertEqual(error as! OnPremConfigError, OnPremConfigError.badSignature)
        }
    }

    func testCachedConfigFetcherAcceptsExpiredOppf() throws {
        let cacheURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).oppf")
        try OnPremConfigTests.expiredOppf.write(to: cacheURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: cacheURL) }

        let fetcher = OnPremCachedConfigFetcher(
            configVerifier: OnPremConfigVerifier(trustedPublicKeys: OnPremConfigTests.publicKeys),
            cacheURL: cacheURL
        )

        let expectation = expectation(description: "fetch")
        var result: Result<OnPremConfig, Error>?
        fetcher.fetch {
            result = $0
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 5)

        let config = try XCTUnwrap(result).get()
        XCTAssertEqual(config.work?.url, "https://work.threemaonprem.initrode.com/")
    }

    func testFetchRequestFailedDescription() {
        let error = OnPremConfigError.fetchRequestFailed(httpStatusCode: 503)

        XCTAssertEqual(error.description, "fetchRequestFailed, HTTP 503")
        XCTAssertTrue(error.localizedDescription.hasSuffix("[fetchRequestFailed, HTTP 503]"))
        XCTAssertEqual(OnPremConfigError.fetchRequestFailed(httpStatusCode: nil).description, "fetchRequestFailed")
        XCTAssertTrue(OnPremConfigErrorObjC.isFetchRequestFailed(error as NSError))
        XCTAssertFalse(OnPremConfigErrorObjC.isFetchRequestFailed(OnPremConfigError.unauthorized as NSError))
    }

    /// The names are shown to the user and support relies on them, thus they must not change
    func testNamesAreStable() {
        let errors: [(OnPremConfigError, String)] = [
            (.badInputOppfData, "badInputOppfData"),
            (.unsupportedVersion, "unsupportedVersion"),
            (.badSignature, "badSignature"),
            (.signatureKeyMismatch, "signatureKeyMismatch"),
            (.missingConfigurationURL, "missingConfigurationURL"),
            (.missingLicenseInfo, "missingLicenseInfo"),
            (.missingPublicKeys, "missingPublicKeys"),
            (.invalidPublicKey, "invalidPublicKey"),
            (.unauthorized, "unauthorized"),
            (.missingWorkConfig, "missingWorkConfig"),
            (.missingAvatarConfig, "missingAvatarConfig"),
            (.missingSafeConfig, "missingSafeConfig"),
            (.missingMediatorConfig, "missingMediatorConfig"),
            (.missingRendezvousConfig, "missingRendezvousConfig"),
            (.missingWebServerInfoConfig, "missingWebServerInfoConfig"),
            (.missingDomainsConfig, "missingDomainsConfig"),
            (.noDomainSpkis, "noDomainSpkis"),
            (.unsupportedDomainMatchMode, "unsupportedDomainMatchMode"),
            (.unsupportedDomainSpkisAlgorithm, "unsupportedDomainSpkisAlgorithm"),
            (.licenseExpired, "licenseExpired"),
            (.fetchRequestFailed(httpStatusCode: 503), "fetchRequestFailed"),
        ]

        for (error, name) in errors {
            XCTAssertEqual(error.name, name)
            XCTAssertTrue(error.localizedDescription.hasSuffix("[\(error.description)]"))
        }
    }

    func testChatConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.chat.hostname, "chat.threemaonprem.initrode.com")
        XCTAssertEqual(OnPremConfigTests.config!.chat.ports, [5222, 443])
        XCTAssertEqual(
            OnPremConfigTests.config!.chat.publicKey,
            Data(base64Encoded: "r9utIHN9ngo21q9OlZcotsQu1f2HwAW2Wi+u6Psp4Wc=")
        )
    }
    
    func testDirectoryConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.directory.url, "https://dir.threemaonprem.initrode.com/directory")
    }
    
    func testBlobConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.blob.uploadUrl, "https://blob.threemaonprem.initrode.com/blob/upload")
        XCTAssertEqual(
            OnPremConfigTests.config!.blob.downloadUrl,
            "https://blob-{blobIdPrefix}.threemaonprem.initrode.com/blob/{blobId}"
        )
        XCTAssertEqual(
            OnPremConfigTests.config!.blob.doneUrl,
            "https://blob-{blobIdPrefix}.threemaonprem.initrode.com/blob/{blobId}/done"
        )
    }
    
    func testWorkConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.work!.url, "https://work.threemaonprem.initrode.com/")
    }
    
    func testAvatarConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.avatar!.url, "https://avatar.threemaonprem.initrode.com/")
    }
    
    func testSafeConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.safe!.url, "https://safe.threemaonprem.initrode.com/")
    }
    
    func testMediatorConfig() {
        XCTAssertEqual(OnPremConfigTests.config!.mediator!.url, "https://mediator.threemaonprem.initrode.com/")
        XCTAssertEqual(
            OnPremConfigTests.config!.mediator!.blob.uploadUrl,
            "https://mediator.threemaonprem.initrode.com/blob/upload"
        )
        XCTAssertEqual(
            OnPremConfigTests.config!.mediator!.blob.downloadUrl,
            "https://mediator.threemaonprem.initrode.com/blob/{blobId}"
        )
        XCTAssertEqual(
            OnPremConfigTests.config!.mediator!.blob.doneUrl,
            "https://mediator.threemaonprem.initrode.com/blob/{blobId}/done"
        )
    }
}
