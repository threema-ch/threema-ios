import Foundation
import Synchronization
@testable import ThreemaFramework

final class ServerConnectorMock: NSObject, ServerConnectorProtocol {

    // Tasks send and reflect from concurrent queues (e.g. one per group member), so the recorded calls are guarded
    var reflectMessageCalls: [Data] {
        get { recordedReflectMessageCalls.withLock { $0 } }
        set { recordedReflectMessageCalls.withLock { $0 = newValue } }
    }

    var sendMessageCalls: [BoxedMessage] {
        get { recordedSendMessageCalls.withLock { $0 } }
        set { recordedSendMessageCalls.withLock { $0 = newValue } }
    }

    var completedProcessingMessageCalls: [BoxedMessage] {
        get { recordedCompletedProcessingMessageCalls.withLock { $0 } }
        set { recordedCompletedProcessingMessageCalls.withLock { $0 = newValue } }
    }

    var disconnectCalls: [ConnectionInitiator] {
        get { recordedDisconnectCalls.withLock { $0 } }
        set { recordedDisconnectCalls.withLock { $0 = newValue } }
    }

    private let recordedReflectMessageCalls = Mutex<[Data]>([])
    private let recordedSendMessageCalls = Mutex<[BoxedMessage]>([])
    private let recordedCompletedProcessingMessageCalls = Mutex<[BoxedMessage]>([])
    private let recordedDisconnectCalls = Mutex<[ConnectionInitiator]>([])

    var reflectMessageClosure: ((_ message: Data) -> NSError?)?
    var sendMessageClosure: ((_ message: BoxedMessage) -> Bool)?

    var connectionStateDelegate: ConnectionStateDelegate?
    var taskExecutionTransactionDelegate: TaskExecutionTransactionDelegate?
    var messageProcessorDelegate: MessageProcessorDelegate?
    var messageListenerDelegate: MessageListenerDelegate?

    var waitMillisecondsBeforSend = 5
    let sendQueue = DispatchQueue(label: "ch.threema.ThreemaFrameworkTests.ServerConnectorMock")

    init(connectionState: ConnectionState, deviceID: Data?, deviceGroupKeys: DeviceGroupKeys?) {
        self.connectionState = connectionState
        self.deviceID = deviceID
        self.deviceGroupKeys = deviceGroupKeys
    }
    
    convenience init(connectionState: ConnectionState) {
        self.init(connectionState: connectionState, deviceID: nil, deviceGroupKeys: nil)
    }
    
    override convenience init() {
        self.init(connectionState: .disconnected)
    }

    // MARK: - ServerConnectorProtocol

    var backgroundEntityManagerForMessageProcessing: NSObject?

    var connectionState: ConnectionState

    var deviceID: Data?
    
    var maximumNumberOfDeviceSlots: NSNumber?

    var deviceGroupKeys: DeviceGroupKeys?

    func name(for connectionState: ConnectionState) -> String {
        "unknown"
    }

    var isAppInBackground = false

    var isIPv6Connection = false
    var isProxyConnection = false
    
    var isRolePromotedToLeader = false

    func connect(initiator: ConnectionInitiator, completionHandler: ((Bool) -> Void)? = nil) {
        // no-op
    }

    func connectWait(initiator: ConnectionInitiator) {
        // no-op
    }

    func connectWaitDoNotUnblockIncomingMessages(initiator: ConnectionInitiator) {
        // no-op
    }
    
    func unblockIncomingMessages() {
        // no-op
    }

    func disconnect(initiator: ConnectionInitiator) {
        recordedDisconnectCalls.withLock { $0.append(initiator) }
    }

    func disconnect(initiator: ConnectionInitiator, force: Bool) {
        recordedDisconnectCalls.withLock { $0.append(initiator) }
    }

    func disconnectWait(initiator: ConnectionInitiator) -> Bool {
        recordedDisconnectCalls.withLock { $0.append(initiator) }
        return true
    }
    
    func reconnect() {
        // no-op
    }

    func deactivateMultiDevice() {
        // no-op
    }

    func registerConnectionStateDelegate(delegate: ConnectionStateDelegate) {
        connectionStateDelegate = delegate
    }

    func unregisterConnectionStateDelegate(delegate: ConnectionStateDelegate) {
        connectionStateDelegate = nil
    }

    // MARK: ConnectionStateDelegate

    func changed(connectionState state: ConnectionState) {
        // no-op
    }
    
    func registerTaskExecutionTransactionDelegate(delegate: TaskExecutionTransactionDelegate) {
        taskExecutionTransactionDelegate = delegate
    }
    
    func unregisterTaskExecutionTransactionDelegate(delegate: TaskExecutionTransactionDelegate) {
        taskExecutionTransactionDelegate = nil
    }
    
    func transactionResponse(_ messageType: UInt8, reason: Data?) {
        taskExecutionTransactionDelegate?.transactionResponse(messageType, reason: reason)
    }
    
    func reflectMessage(_ message: Data) -> Error? {
        recordedReflectMessageCalls.withLock { $0.append(message) }

        return reflectMessageClosure?(message) ?? (connectionState == .loggedIn ? nil : ThreemaError.threemaError(
            "Not logged in",
            withCode: ThreemaProtocolError.notLoggedIn.rawValue
        ))
    }
    
    func send(_ message: BoxedMessage) -> Bool {
        recordedSendMessageCalls.withLock { $0.append(message) }

        if let sendMessageClosure {
            return sendMessageClosure(message)
        }

        if connectionState == .loggedIn {
            // TODO: Should wait here to simulate poor network, but it those not work
            sendQueue.asyncAfter(deadline: .now() + .milliseconds(waitMillisecondsBeforSend)) {
                NotificationCenter.default.post(
                    name: TaskManager.chatMessageAckObserverName(
                        messageID: message.messageID,
                        toIdentity: message.toIdentity
                    ),
                    object: nil
                )
            }
            return true
        }

        return false
    }
    
    func completedProcessingMessage(_ boxmsg: BoxedMessage) -> Bool {
        recordedCompletedProcessingMessageCalls.withLock { $0.append(boxmsg) }
        return connectionState == .loggedIn
    }
    
    func registerMessageListenerDelegate(delegate: MessageListenerDelegate) {
        messageListenerDelegate = delegate
    }

    func unregisterMessageListenerDelegate(delegate: MessageListenerDelegate) {
        if let delegateMsgLis = messageListenerDelegate, delegateMsgLis.isEqual(delegate) {
            messageListenerDelegate = nil
        }
    }

    // MARK: - MessageListenerDelegate

    func messageReceived(listener: MessageListenerDelegate, type: UInt8, data: Data) {
        // no-op
    }

    func registerMessageProcessorDelegate(delegate: MessageProcessorDelegate) {
        messageProcessorDelegate = delegate
    }

    func unregisterMessageProcessorDelegate(delegate: MessageProcessorDelegate) {
        if let delegateMsgPro = messageProcessorDelegate, delegateMsgPro.isEqual(delegate) {
            messageProcessorDelegate = nil
        }
    }

    // MARK: - MessageProcessorDelegate
    
    func beforeDecode() {
        // no-op
    }

    func changedManagedObjectID(_ objectID: NSManagedObjectID) {
        // no-op
    }
    
    func incomingMessageStarted(_ message: AbstractMessage) {
        // no-op
    }
    
    func incomingMessageChanged(_ message: AbstractMessage, baseMessageEntity baseMessageEntityObject: NSObject) {
        // no-op
    }

    func incomingMessageFinished(_ message: AbstractMessage) {
        // no-op
    }

    func readMessage(inConversations: Set<AnyHashable>?) {
        // no-op
    }
    
    func incomingMessageFailed(_ message: BoxedMessage) {
        // no-op
    }

    func incomingAbstractMessageFailed(_ message: AbstractMessage) {
        // no-op
    }
    
    func incomingForwardSecurityMessageWithNoResultFinished(_ message: AbstractMessage) {
        // no-op
    }

    func taskQueueEmpty() {
        messageProcessorDelegate?.taskQueueEmpty()
    }
    
    func chatQueueDry() {
        // no-op
    }

    func reflectionQueueDry() {
        // no-op
    }
        
    func processTypingIndicator(_ message: TypingIndicatorMessage) {
        // no-op
    }
    
    func processVoIPCall(
        _ message: NSObject,
        identity: String,
        onCompletion: @escaping ((any MessageProcessorDelegate)?) -> Void,
        onError: @escaping (any Error, (any MessageProcessorDelegate)?) -> Void
    ) {
        // no-op
    }
    
    func setPushToken(_ pushToken: Data) {
        // no-op
    }
    
    func removePushToken() {
        // no-op
    }
    
    func removeVoIPPushToken() {
        // no-op
    }
    
    func clearDeviceCookieChangedIndicator() {
        // no-op
    }
}
