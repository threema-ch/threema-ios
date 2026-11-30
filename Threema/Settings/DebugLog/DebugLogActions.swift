import CocoaLumberjackSwift
import FileUtility
import ThreemaFramework
import UIKit

/// Starts, stops, shares and clears the debug log, for the advanced settings and the `DebugLogView`
enum DebugLogActions {

    /// Size of the debug log and the setup logs, as shared by `shareDebugLog(includeDebugLog:from:)`
    static var size: Int64 {
        LogManager.getLoggerOutputSize(for: .debugDirectoryLog) + setupLogsSize
    }

    static var hasLog: Bool {
        size > 0
    }

    static func startLogging() {
        LogManager.addLogger(for: .debugDirectoryLog)
        logHeader()
    }

    static func stopLogging() {
        DDLogNotice("Logging stopped")
        LogManager.removeLogger(for: .debugDirectoryLog)
    }

    /// Clears the debug log and the setup logs
    static func clear(isLogging: Bool) {
        LogManager.clearLoggerOutput(for: .debugDirectoryLog)
        LogManager.clearSetupLogs()
        if isLogging {
            logHeader()
        }
    }

    /// Written without turning on the debug log, so they cover the onboarding and the DualLock screens
    static var setupLogsSize: Int64 {
        LogManager.setupLogsSize
    }

    /// Shares the debug log zipped together with the setup logs
    ///
    /// - Parameter includeDebugLog: `false` where the passcode or DualLock might protect the debug log
    static func shareDebugLog(includeDebugLog: Bool = true, from viewController: UIViewController) {
        guard let zipURL = LogManager.zipDebugLog(includeDebugLog: includeDebugLog) else {
            return
        }
        share(zipURL, from: viewController) {
            try? FileUtility.shared?.delete(at: zipURL)
        }
    }

    private static func share(_ url: URL, from viewController: UIViewController, completion: @escaping () -> Void) {
        let activityViewController = UIActivityViewController(activityItems: [url], applicationActivities: nil)

        activityViewController.completionWithItemsHandler = { _, _, _, _ in
            completion()
        }

        if viewController.traitCollection.horizontalSizeClass == .regular {
            activityViewController.popoverPresentationController?.sourceView = viewController.view
            activityViewController.popoverPresentationController?.sourceRect = CGRectMake(
                viewController.view.bounds.maxX,
                viewController.view.bounds.midY,
                0,
                0
            )
        }

        viewController.present(activityViewController, animated: true)
    }

    private static func logHeader() {
        DDLogNotice("Logging started")

        DebugLog.logAppVersion()
        // Both crash before DualLock is resolved, e.g. during onboarding
        if RemoteSecretProvider.isRemoteSecretManagerSet {
            DebugLog.logAppConfiguration()
            DebugLog.logLocalIdentity()
        }
    }
}
