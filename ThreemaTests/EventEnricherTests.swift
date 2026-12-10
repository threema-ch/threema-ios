import SentrySwift
import Testing
@testable import Threema

@MainActor
struct EventEnricherTests {

    @Test("Derives an anonymized user from the app device hash")
    func derivesAnonymizedUserFromAppDeviceHash() {
        var savedAppDevice: String?
        let enricher = EventEnricher(saveAppDevice: { savedAppDevice = $0 })

        let event = SentryHeaders.Event()
        event.context = ["app": ["device_app_hash": "abc123"]]

        enricher.enrich(event)

        #expect(savedAppDevice == "abc123")
        // swiftformat:disable:next acronyms
        #expect(event.user?.userId == "abc123")
    }

    @Test("Falls back to the persisted app device hash when the event carries none")
    func withoutAppDeviceHashFallsBackToPersistedHash() {
        var savedAppDevice: String?
        let enricher = EventEnricher(saveAppDevice: { savedAppDevice = $0 }, loadAppDevice: { "persisted" })

        let event = SentryHeaders.Event()
        event.context = ["app": [:]]
        // swiftformat:disable:next acronyms
        event.user = SentryHeaders.User(userId: "sdk-installation-id")

        enricher.enrich(event)

        #expect(savedAppDevice == nil)
        // swiftformat:disable:next acronyms
        #expect(event.user?.userId == "persisted")
    }

    @Test("Removes the user when neither the event nor the settings hold an app device hash")
    func withoutAnyAppDeviceHashRemovesUser() {
        let enricher = EventEnricher(saveAppDevice: { _ in }, loadAppDevice: { nil })

        let event = SentryHeaders.Event()
        event.context = ["app": [:]]
        // swiftformat:disable:next acronyms
        event.user = SentryHeaders.User(userId: "sdk-installation-id")

        enricher.enrich(event)

        #expect(event.user == nil)
    }
}
