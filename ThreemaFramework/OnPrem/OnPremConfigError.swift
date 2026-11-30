// swiftformat:disable acronyms

import Foundation
import ThreemaMacros

enum OnPremConfigError: Error, Equatable {
    case badInputOppfData
    case unsupportedVersion
    case badSignature
    case signatureKeyMismatch
    case missingConfigurationURL
    case missingLicenseInfo
    case missingPublicKeys
    case invalidPublicKey
    case unauthorized
    case missingWorkConfig
    case missingAvatarConfig
    case missingSafeConfig
    case missingMediatorConfig
    case missingRendezvousConfig
    case missingWebServerInfoConfig
    case missingDomainsConfig
    case noDomainSpkis
    case unsupportedDomainMatchMode
    case unsupportedDomainSpkisAlgorithm
    case licenseExpired
    /// The OPPF couldn't be downloaded
    /// - Parameter httpStatusCode: HTTP status code of the response, `nil` if there was no HTTP response
    case fetchRequestFailed(httpStatusCode: Int?)

    /// Name shown to the user, must not change because support relies on it (written out on purpose, so renaming a
    /// case doesn't change it)
    var name: String {
        switch self {
        case .badInputOppfData: "badInputOppfData"
        case .unsupportedVersion: "unsupportedVersion"
        case .badSignature: "badSignature"
        case .signatureKeyMismatch: "signatureKeyMismatch"
        case .missingConfigurationURL: "missingConfigurationURL"
        case .missingLicenseInfo: "missingLicenseInfo"
        case .missingPublicKeys: "missingPublicKeys"
        case .invalidPublicKey: "invalidPublicKey"
        case .unauthorized: "unauthorized"
        case .missingWorkConfig: "missingWorkConfig"
        case .missingAvatarConfig: "missingAvatarConfig"
        case .missingSafeConfig: "missingSafeConfig"
        case .missingMediatorConfig: "missingMediatorConfig"
        case .missingRendezvousConfig: "missingRendezvousConfig"
        case .missingWebServerInfoConfig: "missingWebServerInfoConfig"
        case .missingDomainsConfig: "missingDomainsConfig"
        case .noDomainSpkis: "noDomainSpkis"
        case .unsupportedDomainMatchMode: "unsupportedDomainMatchMode"
        case .unsupportedDomainSpkisAlgorithm: "unsupportedDomainSpkisAlgorithm"
        case .licenseExpired: "licenseExpired"
        case .fetchRequestFailed: "fetchRequestFailed"
        }
    }
}

// MARK: - CustomStringConvertible

extension OnPremConfigError: CustomStringConvertible {
    /// Shown to the user and in the log, e.g. `fetchRequestFailed, HTTP 503`
    var description: String {
        if case let .fetchRequestFailed(httpStatusCode?) = self {
            return "\(name), HTTP \(httpStatusCode)"
        }
        return name
    }
}

// MARK: - LocalizedError

extension OnPremConfigError: LocalizedError {
    public var errorDescription: String? {
        "\(localizedMessage) [\(description)]"
    }

    private var localizedMessage: String {
        switch self {
        case .badInputOppfData, .badSignature, .signatureKeyMismatch, .missingConfigurationURL,
             .missingLicenseInfo, .missingPublicKeys, .invalidPublicKey, .missingWorkConfig,
             .missingAvatarConfig, .missingSafeConfig, .missingMediatorConfig,
             .missingRendezvousConfig, .missingWebServerInfoConfig, .missingDomainsConfig,
             .noDomainSpkis, .unsupportedDomainMatchMode, .unsupportedDomainSpkisAlgorithm:
            String.localizedStringWithFormat(
                #localize("enter_license_onprem_config_invalid"),
                TargetManager.appName
            )

        case .fetchRequestFailed:
            String.localizedStringWithFormat(
                #localize("enter_license_onprem_config_unavailable"),
                TargetManager.appName
            )

        case .unsupportedVersion:
            String.localizedStringWithFormat(
                #localize("enter_license_onprem_version_unsupported"),
                TargetManager.appName
            )

        case .unauthorized, .licenseExpired:
            String.localizedStringWithFormat(
                #localize("enter_license_onprem_credentials_invalid"),
                TargetManager.appName
            )
        }
    }
}

// MARK: - OnPremConfigErrorObjC

@objc public final class OnPremConfigErrorObjC: NSObject {
    /// The OPPF couldn't be downloaded (e.g. the server is temporarily unavailable), this says nothing about the
    /// validity of the license
    @objc public static func isFetchRequestFailed(_ error: NSError?) -> Bool {
        guard let error, case .fetchRequestFailed? = (error as Error) as? OnPremConfigError else {
            return false
        }
        return true
    }
}
