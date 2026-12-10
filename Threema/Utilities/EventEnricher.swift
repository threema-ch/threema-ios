import Foundation
import SentrySwift
import ThreemaFramework

/// Identifies an event by the anonymized app device hash instead of by the user.
struct EventEnricher {

    var saveAppDevice: (String) -> Void = { UserSettings.shared()?.sentryAppDevice = $0 }
    var loadAppDevice: () -> String? = { UserSettings.shared()?.sentryAppDevice }

    func enrich(_ event: SentryHeaders.Event) {
        guard let appDevice = event.context?["app"]?["device_app_hash"] as? String else {
            // MetricKit events from an earlier run have no hash, and the SDK set its installation ID
            // swiftformat:disable:next acronyms
            event.user = loadAppDevice().map { SentryHeaders.User(userId: $0) }
            return
        }

        // Displayed under Settings -> Advanced
        saveAppDevice(appDevice)

        // swiftformat:disable:next acronyms
        event.user = SentryHeaders.User(userId: appDevice)
    }
}
