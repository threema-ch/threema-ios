import CocoaLumberjackSwift
import Foundation
import Synchronization

final class DDLoggerMock: DDAbstractLogger {
    /// Appended on the logger queue and read on the test thread, so guarded
    var logMessages: [DDLogMessage] {
        get { recordedLogMessages.withLock { $0 } }
        set { recordedLogMessages.withLock { $0 = newValue } }
    }

    private let recordedLogMessages = Mutex<[DDLogMessage]>([])

    func exists(message: String) -> Bool {
        DDLog.flushLog()

        return !logMessages.filter { logMsg in
            logMsg.message == message
        }.isEmpty
    }

    func starts(with message: String) -> Bool {
        DDLog.flushLog()

        return !logMessages.filter { logMsg in
            logMsg.message.starts(with: message)
        }.isEmpty
    }

    override func log(message logMessage: DDLogMessage) {
        recordedLogMessages.withLock { $0.append(logMessage) }
    }
}
