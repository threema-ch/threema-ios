import SwiftUI
import ThreemaFramework
import ThreemaMacros

/// The debug log for screens where the advanced settings can't be reached (e.g. during onboarding or DualLock). Opened
/// by holding two fingers on the screen for 3 seconds, see `RootCoordinator.showDebugLogIfAllowed()`. The setup logs
/// are always shared with it.
struct DebugLogView: View {

    enum Log {
        /// The debug log, which the user turns on, and the setup logs
        case debug
        /// Only the setup logs, where the passcode or DualLock might protect the debug log or it can't be turned on yet
        case setupLogs
    }

    let log: Log
    let share: () -> Void
    let close: () -> Void

    @State private var isLogging = UserSettings.shared().validationLogging
    /// Size of everything shared
    @State private var size: Int64 = 0
    @State private var showClearConfirmation = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if log == .debug {
                        Toggle(isOn: $isLogging) {
                            Text(#localize("settings_advanced_debug_log_title"))
                        }
                        .disabled(TargetManager.isSandbox)
                        .onChange(of: isLogging) {
                            UserSettings.shared().validationLogging = isLogging
                            // Otherwise a `SettingsStore` writes its old value back with its next change
                            NotificationCenter.default.post(
                                name: NSNotification.Name(rawValue: kNotificationSettingStoreSynchronization),
                                object: nil
                            )
                            if isLogging {
                                DebugLogActions.startLogging()
                            }
                            else {
                                DebugLogActions.stopLogging()
                            }
                            updateSize()
                        }
                    }

                    HStack {
                        Text(#localize("settings_advanced_debug_log_size_title"))
                        Spacer()
                        Text(size, format: .byteCount(style: .file, spellsOutZero: false))
                            .foregroundColor(.secondary)
                    }

                    Button {
                        share()
                    } label: {
                        Text(#localize("settings_advanced_debug_log_share_title"))
                    }
                    .disabled(size == 0)

                    if log == .debug {
                        Button(role: .destructive) {
                            showClearConfirmation = true
                        } label: {
                            Text(#localize("settings_advanced_debug_log_clear_log_title"))
                        }
                        .disabled(size == 0)
                        .confirmationDialog(
                            #localize("debug_log_clear"),
                            isPresented: $showClearConfirmation,
                            titleVisibility: .visible
                        ) {
                            Button(#localize("debug_log_clear"), role: .destructive) {
                                DebugLogActions.clear(isLogging: isLogging)
                                updateSize()
                            }
                        }
                    }
                }
            }
            .navigationTitle(#localize("settings_advanced_debug_log_section_header"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton {
                        close()
                    }
                }
            }
            .onAppear {
                updateSize()
            }
        }
    }

    private func updateSize() {
        size =
            switch log {
            case .debug:
                DebugLogActions.size
            case .setupLogs:
                DebugLogActions.setupLogsSize
            }
    }
}

/// Presents `DebugLogView`, see `RootCoordinator.showDebugLogIfAllowed()`
final class DebugLogViewController: UIHostingController<DebugLogView> {

    /// The actions of `DebugLogView`, they need the view controller, which only exists after `super.init`
    private final class Actions {
        weak var viewController: UIViewController?

        private let log: DebugLogView.Log

        init(log: DebugLogView.Log) {
            self.log = log
        }

        func share() {
            guard let viewController else {
                return
            }
            DebugLogActions.shareDebugLog(includeDebugLog: log == .debug, from: viewController)
        }

        func close() {
            viewController?.dismiss(animated: true)
        }
    }

    init(log: DebugLogView.Log) {
        let actions = Actions(log: log)
        super.init(rootView: DebugLogView(log: log, share: actions.share, close: actions.close))
        actions.viewController = self
    }

    @available(*, unavailable)
    @MainActor dynamic required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
