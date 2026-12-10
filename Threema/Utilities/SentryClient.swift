import CocoaLumberjackSwift
import FileUtility
import Foundation
import SentrySwift
import ThreemaFramework
import ThreemaMacros

/// Hands a non-`Sendable` Sentry `Event` from Sentry's queue to the main actor
private struct EventBox: @unchecked Sendable {
    let event: Event
}

/// Sends crash reports to Sentry once the user consented
final class SentryClient: NSObject, @unchecked Sendable {

    static let shared = SentryClient()

    private static let sentryNotEnabled = "SENTRY_NOT_ENABLED"
    private static var didStart = false
    private static let maxPendingReports = 10

    private let ledger = SentryConsentLedger(maxPendingReports: SentryClient.maxPendingReports)
    private let sanitizer = EventSanitizer()
    private let enricher = EventEnricher()

    // MARK: - Lifecycle

    override private init() {
        super.init()
    }

    // MARK: - Start

    /// Create Sentry and start crash handler.
    func start() {
        #if DISABLE_SENTRY
            return
        #endif

        guard !ProcessInfoHelper.isRunningForScreenshots else {
            return
        }

        guard !SettingsBundleHelper.disableSentry else {
            return
        }

        guard SentryClient.isEnabled() else {
            return
        }

        guard !SentryClient.didStart else {
            return
        }

        guard
            let sentryDsn = BundleUtil.object(forInfoDictionaryKey: "SentryClientDsn") as? String,
            !sentryDsn.isEmpty
        else {
            DDLogError("Could not retrieve sentryDsn from bundle. Sentry will not be started.")
            return
        }

        SentryClient.didStart = true

        SentrySDK.start { options in

            options.dsn = sentryDsn
            options.environment = EnvironmentType.current.description

            options.enableAutoSessionTracking = false
            options.enableNetworkTracking = false
            options.enableCaptureFailedRequests = false
            options.appHangTimeoutInterval = TimeInterval(10)

            options.enableMetricKit = true

            // We disable hang tracking since the reports were inconsistent
            options.enableAppHangTracking = false
            options.enableReportNonFullyBlockingAppHangs = false

            options.maxBreadcrumbs = 0
            options.enableAutoBreadcrumbTracking = false
            options.enableNetworkBreadcrumbs = false

            // Session Replay is installed even at zero sample rates and would swizzle `sendEvent`
            options.enableSwizzling = false

            options.beforeSend = { event in
                self.handle(event: event)
            }
        }

        // SentryCrash replaces the `SIG_IGN` disposition for `SIGPIPE` set at launch
        AppLauncher.ignoreSIGPIPE()
    }

    // MARK: - Event handling

    /// Drops the event and asks for consent; a consented event is re-captured and passes the second time
    private func handle(event: Event) -> Event? {
        // swiftformat:disable:next acronyms
        let eventID = event.eventId.sentryIdString

        switch ledger.consumeConsent(eventID: eventID) {
        case let .consented(context):
            // Re-capturing applies the current run's context
            if let context {
                event.context = context
            }

            prepare(event)

            return event

        case .notConsented:
            prepare(event)
            askForConsent(about: event, eventID: eventID)

            return nil
        }
    }

    private func prepare(_ event: Event) {
        enricher.enrich(event)
        sanitizer.sanitize(event)
    }

    private func askForConsent(about event: Event, eventID: String) {
        switch ledger.reservePending(eventID: eventID, context: event.context) {
        case .reserved:
            break

        case .alreadyPending:
            DDLogNotice("[Sentry] Crash report \(eventID) is already waiting for a decision.")
            return

        case .capReached:
            DDLogWarn(
                "[Sentry] \(SentryClient.maxPendingReports) crash reports are already waiting for a decision, dropping \(eventID)."
            )
            return
        }

        let box = EventBox(event: event)
        Task { @MainActor in
            SentryCrashConsentPresenter.shared.enqueue(box.event, eventID: eventID) { [weak self] decision in
                self?.apply(decision, to: box.event, eventID: eventID)
            }
        }
    }

    @MainActor
    private func apply(
        _ decision: SentryCrashConsentPresenter.Decision,
        to event: Event,
        eventID: String
    ) {
        guard decision.send else {
            ledger.drop(eventID: eventID)

            DDLogNotice("[Sentry] User declined to send crash report \(eventID).")
            return
        }

        ledger.recordConsent(eventID: eventID)

        SentrySDK.capture(event: event)

        if let comment = decision.comment {
            let feedback = SentryFeedback(
                message: comment,
                name: nil,
                email: nil,
                // swiftformat:disable:next acronyms
                associatedEventId: event.eventId
            )
            SentrySDK.capture(feedback: feedback)
        }
    }

    /// A ``sentryNotEnabled`` file in the documents directory (reachable over Finder file sharing) keeps
    /// Sentry off, for an app that crashes on start because of Sentry
    private static func isEnabled() -> Bool {
        !FileUtility.shared
            .fileExists(at: FileUtility.shared.appDocumentsDirectory?.appendingPathComponent(sentryNotEnabled))
    }
}
