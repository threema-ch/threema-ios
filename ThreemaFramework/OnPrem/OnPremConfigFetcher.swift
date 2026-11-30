import CocoaLumberjackSwift
import FileUtility
import Foundation
import Keychain

protocol OnPremConfigFetcherDelegate: AnyObject {
    func oppfFileUpdated()
}

final class OnPremConfigFetcher: OnPremConfigFetcherProtocol {
    private let configDownloader: OnPremConfigDownloaderProtocol
    private let configVerifier: OnPremConfigVerifierProtocol
    private let cacheURL: URL
    private weak var delegate: OnPremConfigFetcherDelegate?

    private static var currentTask: Task<OnPremConfig, any Error>? = nil
    /// Whether `currentTask` fetches in recovery mode
    private static var isCurrentTaskRecovery = false
    private var cachedConfig: OnPremConfig?

    init(
        configDownloader: OnPremConfigDownloaderProtocol,
        configVerifier: OnPremConfigVerifierProtocol,
        cacheURL: URL,
        delegate: OnPremConfigFetcherDelegate
    ) {
        self.configDownloader = configDownloader
        self.configVerifier = configVerifier
        self.cacheURL = cacheURL
        self.delegate = delegate
    }
    
    func fetch(completionHandler: @escaping (Swift.Result<OnPremConfig, Error>) -> Void) {
        DDLogVerbose("[Fetch OPPF] New fetch")

        // If a task already runs we wait for the result. If no task exists we create a new one and wait on it
        //
        // Note: This is intentionally not fully race safe if the fetch task should only be run once. We landed on this
        // implementation to keep the code more readable and because multiple request to fetch the OPPF are not too
        // resource intensive. This could be fixed by protecting the access of `currentTask` either by making this class
        // an actor or using some sort of mutex or queue.
        Task {
            let isRecoveryModeEnabled = await self.configDownloader.isRecoveryModeEnabled

            // The cache is never reset. Thus we can take this shortcut if the config is already cached
            if !isRecoveryModeEnabled, let cachedConfig {
                DDLogVerbose("[Fetch OPPF] Getting from cache")
                completionHandler(.success(cachedConfig))
                return
            }

            if let currentTask = OnPremConfigFetcher.currentTask {
                // A regular fetch must not answer a recovery: its pinning failure is what started the recovery
                guard isRecoveryModeEnabled, !OnPremConfigFetcher.isCurrentTaskRecovery else {
                    DDLogVerbose("[Fetch OPPF] Load existing fetch task to wait on it")
                    await completionHandler(Self.result(of: currentTask))
                    return
                }
                DDLogVerbose("[Fetch OPPF] Wait for the regular fetch task before fetching in recovery mode")
                let regularResult = await Self.result(of: currentTask)
                if case .success = regularResult {
                    // The regular fetch got a new OPPF and left the recovery mode, no fallback needed
                    completionHandler(regularResult)
                    return
                }
            }

            DDLogVerbose("[Fetch OPPF] Create new fetch task (recovery mode: \(isRecoveryModeEnabled))")
            let task = Task {
                try await self.fetchAndLeaveRecoveryModeOnFailure(isRecoveryModeEnabled: isRecoveryModeEnabled)
            }
            OnPremConfigFetcher.currentTask = task
            OnPremConfigFetcher.isCurrentTaskRecovery = isRecoveryModeEnabled

            let result = await Self.result(of: task)
            if OnPremConfigFetcher.currentTask == task {
                OnPremConfigFetcher.currentTask = nil
            }
            completionHandler(result)
        }
    }

    private static func result(of task: Task<OnPremConfig, any Error>) async -> Swift.Result<OnPremConfig, Error> {
        do {
            return try await .success(task.value)
        }
        catch {
            return .failure(error)
        }
    }

    /// - Parameter isRecoveryModeEnabled: Whether this fetch runs in recovery mode. Only then a failure leaves it,
    ///   because a regular fetch that fails while a recovery was started meanwhile must not end that recovery.
    private func fetchAndLeaveRecoveryModeOnFailure(isRecoveryModeEnabled: Bool) async throws -> OnPremConfig {
        do {
            return try await fetch(isRecoveryModeEnabled: isRecoveryModeEnabled)
        }
        catch {
            DDLogError("[Fetch OPPF] Fetch failed (recovery mode: \(isRecoveryModeEnabled)): \(error)")
            guard isRecoveryModeEnabled else {
                throw error
            }
            await leaveRecoveryMode()
            if case .fetchRequestFailed = error as? OnPremConfigError {
                DDLogVerbose(
                    "[Fetch OPPF] Fetch failed while in recovery, wait 10s to avoid too many requests in a short time"
                )
                try await Task.sleep(seconds: 10)
            }
            throw error
        }
    }

    /// The fallback OPPF couldn't be loaded (e.g. it isn't activated in the cockpit). Without leaving the recovery mode
    /// every following fetch would only load the fallback OPPF and fail too, until the app is restarted.
    private func leaveRecoveryMode() async {
        DDLogNotice("[Fetch OPPF] Fetch failed in recovery mode, leave recovery mode")
        await configDownloader.enableRecoveryMode(false)
    }

    private func fetch(isRecoveryModeEnabled: Bool) async throws -> OnPremConfig {
        if !isRecoveryModeEnabled, let cachedConfig {
            DDLogVerbose("[Fetch OPPF] Getting from cache 2")
            return cachedConfig
        }

        DDLogNotice("[Fetch OPPF] Fetch from server (recovery mode: \(isRecoveryModeEnabled))")
        let result = try await configDownloader.downloadData()

        guard let httpResponse = result.response as? HTTPURLResponse else {
            DDLogError("[Fetch OPPF] Response is not an HTTP response")
            throw OnPremConfigError.fetchRequestFailed(httpStatusCode: nil)
        }

        switch httpResponse.statusCode {
        case 400:
            DDLogError("[Fetch OPPF] HTTP status code: \(httpResponse.statusCode)")
            if isRecoveryModeEnabled {
                DDLogError("[Fetch OPPF] HTTP Authorization contains user or password")
            }
            throw OnPremConfigError.fetchRequestFailed(httpStatusCode: httpResponse.statusCode)
        case 401:
            DDLogError("[Fetch OPPF] HTTP status code: \(httpResponse.statusCode)")
            // The body is not always JSON (e.g. from a proxy), the status code is enough
            if let oppf = try? JSONSerialization.jsonObject(with: result.oppfData, options: .allowFragments) as? [
                String: String
            ],
                let errorString = oppf["error"] {
                DDLogError("[Fetch OPPF] HTTP error message: \(errorString)")
            }
            if isRecoveryModeEnabled {
                DDLogError("[Fetch OPPF] HTTP Authorization contains user or password")
            }
            throw OnPremConfigError.unauthorized
        case 404:
            DDLogError("[Fetch OPPF] HTTP status code: \(httpResponse.statusCode)")
            if isRecoveryModeEnabled {
                DDLogError(
                    "[Fetch OPPF] The temporary fallback has not been activated via cockpit"
                )
            }
            throw OnPremConfigError.fetchRequestFailed(httpStatusCode: httpResponse.statusCode)
        case 429:
            DDLogError("[Fetch OPPF] HTTP status code: \(httpResponse.statusCode)")
            if isRecoveryModeEnabled {
                DDLogError("[Fetch OPPF] License check exceeds quota per IP per minute")
            }
            throw OnPremConfigError.fetchRequestFailed(httpStatusCode: httpResponse.statusCode)
        case 200:
            DDLogNotice("[Fetch OPPF] Fetch was successful")
        default:
            DDLogError("[Fetch OPPF] Untreated HTTP status code: \(httpResponse.statusCode)")
            throw OnPremConfigError.fetchRequestFailed(httpStatusCode: httpResponse.statusCode)
        }

        guard let oppfString = String(data: result.oppfData, encoding: .utf8) else {
            throw OnPremConfigError.badInputOppfData
        }
        
        if oppfString == "Unauthorized" {
            throw OnPremConfigError.unauthorized
        }
        let config = try configVerifier.verify(oppfData: oppfString, checkExpiration: true)
        cachedConfig = config

        // Caches the new OPPF file and reset cached pins
        FileUtility.shared.write(contents: result.oppfData, to: cacheURL)
        await configDownloader.enableRecoveryMode(false)

        delegate?.oppfFileUpdated()

        NotificationCenter.default.post(name: .resetSSLCAHelperCache, object: nil)

        return config
    }
}
