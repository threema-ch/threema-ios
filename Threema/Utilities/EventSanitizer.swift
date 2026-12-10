import Foundation
import SentrySwift
import ThreemaFramework

/// Strips everything that must never leave the device from a Sentry `Event`.
struct EventSanitizer {

    private enum ContextKey {
        /// `NSException.userInfo`, which can hold Core Data objects with all their attribute values
        static let exceptionUserInfo = "user info"
        static let device = "device"
        static let deviceState = [
            "connection_type",
            "connection_effective_type",
            "hinge_status",
            "low_power_mode",
        ]
    }

    /// Local contact identities to redact from exception descriptions. Defaults to the Core Data store.
    var contactIdentities: () -> Set<String> = { EventSanitizer.storedContactIdentities() }

    /// Removes everything we never want to upload
    func sanitize(_ event: SentryHeaders.Event) {
        event.threads?.forEach { $0.stacktrace?.registers = [:] }
        event.exceptions?.forEach { $0.stacktrace?.registers = [:] }

        event.user?.geo = nil
        event.user?.ipAddress = nil

        event.context?[ContextKey.exceptionUserInfo] = nil
        for key in ContextKey.deviceState {
            event.context?[ContextKey.device]?[key] = nil
        }

        if let exceptions = event.exceptions, !exceptions.isEmpty {
            let identities = contactIdentities()

            for exception in exceptions {
                guard let value = exception.value else {
                    continue
                }
                
                exception.value = redact(exceptionDescription: value, identities: identities)
            }
        }
    }

    /// Truncates every line from the first sensitive keyword on and replaces local contact identities.
    func redact(exceptionDescription: String, identities: Set<String>) -> String {
        let keys = [
            "encryptionKey",
            "k:",
            "password",
            "blobId",
            "blobThumbnailId",
            "\"k\"",
            "\\\"k\\\"",
            "json",
            "text",
            // CoreData `Contact`
            "cnContactId",
            "firstName",
            "lastName",
            "publicNickname",
            "sortInitial",
        ]

        var linesArray = exceptionDescription.linesArray

        for i in 0..<linesArray.count {
            for k in keys {
                if let range = linesArray[i].range(of: k) {
                    linesArray[i] = String(linesArray[i][..<range.lowerBound]) + "***redacted***"
                }
            }
            for id in identities {
                if linesArray[i].contains(id) {
                    linesArray[i] = linesArray[i].replacingOccurrences(of: id, with: "***redacted***")
                }
            }
        }

        return linesArray.joined(separator: "\n")
    }

    // Runs on Sentry's queue, which must not wait for the main thread
    private static func storedContactIdentities() -> Set<String> {
        BusinessInjector.ui.runInBackgroundAndWait { injector in
            injector.entityManager.entityFetcher.contactIdentities()
        }
    }
}
