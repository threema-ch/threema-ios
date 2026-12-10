import Foundation
import PromiseKit
import ThreemaProtocols

public enum MessageReceiverError: Error {
    case reflectMessageFailed
    case responseTimeout
    case encodingFailed
    case decodingFailed
}

final class MessageReceiver {
    private let serverConnector: ServerConnectorProtocol
    private let userSettings: UserSettingsProtocol
    private let mediatorMessageProtocol: MediatorMessageProtocolProtocol

    /// Calls the passed closure when the wait for a mediator response times out
    private let scheduleResponseTimeout: (_ timeoutHandler: @escaping () -> Void) -> Void

    required init(
        serverConnector: ServerConnectorProtocol,
        userSettings: UserSettingsProtocol,
        mediatorMessageProtocol: MediatorMessageProtocolProtocol,
        scheduleResponseTimeout: @escaping (_ timeoutHandler: @escaping () -> Void) -> Void = { timeoutHandler in
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(10), execute: timeoutHandler)
        }
    ) {
        self.serverConnector = serverConnector
        self.userSettings = userSettings
        self.mediatorMessageProtocol = mediatorMessageProtocol
        self.scheduleResponseTimeout = scheduleResponseTimeout
    }

    /// Send get devices info to Mediator server and get linked/paired devices.
    /// - Parameter deviceID: Own device ID for calculating other devices
    /// - Returns: Linked/paired other devices
    /// - Throws: MultiDeviceManagerError.multiDeviceNotActivated, MessageReceiverError
    func requestDevicesInfo(thisDeviceID deviceID: Data) -> Promise<[DeviceInfo]> {
        firstly {
            Guarantee { $0(userSettings.enableMultiDevice) }
        }
        .then { (isMultiDeviceRegistered: Bool) -> Promise<Data?> in
            guard isMultiDeviceRegistered else {
                throw MultiDeviceManagerError.multiDeviceNotActivated
            }

            return Promise { $0.fulfill(self.mediatorMessageProtocol.encodeGetDeviceList()) }
        }
        .then { (getDevicesList: Data?) -> Promise<D2m_DevicesInfo?> in
            guard let getDevicesList else {
                throw MessageReceiverError.encodingFailed
            }

            return self.reflect(getDevicesList) { type, data -> D2m_DevicesInfo?? in
                guard type == MediatorMessageProtocol.MEDIATOR_MESSAGE_TYPE_DEVICE_INFO else {
                    return nil
                }
                return .some(self.mediatorMessageProtocol.decodeDevicesInfo(message: data))
            }
        }
        .map { (devicesInfo: D2m_DevicesInfo?) -> [DeviceInfo] in
            guard let devicesInfo else {
                throw MessageReceiverError.decodingFailed
            }

            // Convert multi device protocol objects to business objects
            var devices: [DeviceInfo] = []

            for item in devicesInfo.augmentedDeviceInfo
                .filter({ $0.key.littleEndianData.hexString != deviceID.hexString }) {
                var label = "Unknown"
                var platform: Platform = .unspecified
                var platformDetails = "Unknown"
                if !item.value.encryptedDeviceInfo.isEmpty,
                   let decryptedDeviceInfo = self.mediatorMessageProtocol
                   .decryptByte(
                       data: item.value.encryptedDeviceInfo,
                       key: self.serverConnector.deviceGroupKeys!.dgdik
                   ),
                   let decodedDeviceInfo = self.mediatorMessageProtocol.decodeDeviceInfo(message: decryptedDeviceInfo) {
                    label = decodedDeviceInfo.label
                    platform = Platform(rawValue: decodedDeviceInfo.platform.rawValue) ?? .unspecified
                    platformDetails = "\(decodedDeviceInfo.appVersion) • \(decodedDeviceInfo.platformDetails)"
                }

                let badge = item.value.deviceSlotExpirationPolicy == .volatile ? "Volatile Session" : nil
                devices.append(DeviceInfo(
                    deviceID: item.key,
                    label: label,
                    lastLoginAt: Date(millisecondsSince1970: item.value.lastDisconnectAt),
                    badge: badge,
                    platform: platform,
                    platformDetails: platformDetails
                ))
            }

            return devices
        }
    }

    /// Send drop device to Mediator server.
    /// - Parameter device: Linked/paired device that will be dropped
    /// - Throws: MultiDeviceManagerError.multiDeviceNotActivated, MessageReceiverError
    func requestDropDevice(device: DeviceInfo) -> Promise<Void> {
        firstly {
            Guarantee { $0(userSettings.enableMultiDevice) }
        }
        .then { (isMultiDeviceRegistered: Bool) -> Guarantee<Data?> in
            guard isMultiDeviceRegistered else {
                throw MultiDeviceManagerError.multiDeviceNotActivated
            }

            return Guarantee { $0(self.mediatorMessageProtocol.encodeDropDevice(deviceID: device.deviceID)) }
        }
        .then { (dropDevice: Data?) -> Promise<Void> in
            guard let dropDevice else {
                throw MessageReceiverError.encodingFailed
            }

            return self.reflect(dropDevice) { type, data -> Void? in
                guard type == MediatorMessageProtocol.MEDIATOR_MESSAGE_TYPE_DROP_DEVICE_ACK,
                      let dropDeviceAck = self.mediatorMessageProtocol.decodeDropDeviceAck(message: data),
                      dropDeviceAck.deviceID == device.deviceID
                else {
                    return nil
                }
                return ()
            }
        }
    }

    // MARK: - Private functions

    /// Reflects `message` and waits for the first mediator message that `response` maps to a non-`nil` value
    ///
    /// Waiting does not block a thread: the listener resolves the returned promise, and `scheduleResponseTimeout`
    /// rejects it with `MessageReceiverError.responseTimeout` if no matching message arrives first.
    /// - Parameters:
    ///   - message: Message to reflect
    ///   - response: Maps a received mediator message to the response, `nil` if the message is not the response
    /// - Returns: The response
    private func reflect<Response>(
        _ message: Data,
        awaiting response: @escaping (_ type: UInt8, _ data: Data) -> Response?
    ) -> Promise<Response> {
        let (promise, resolver) = Promise<Response>.pending()

        let messageListener = MessageListener { type, data in
            if let value = response(type, data) {
                resolver.fulfill(value)
            }
        }
        serverConnector.registerMessageListenerDelegate(delegate: messageListener)

        if let error = serverConnector.reflectMessage(message) {
            resolver.reject(error)
        }
        else if promise.isPending {
            scheduleResponseTimeout {
                resolver.reject(MessageReceiverError.responseTimeout)
            }
        }

        return promise.ensure {
            self.serverConnector.unregisterMessageListenerDelegate(delegate: messageListener)
        }
    }

    private class MessageListener: NSObject, MessageListenerDelegate {
        typealias MessageListenerResponse = (_ type: UInt8, _ data: Data) -> Void

        private let response: MessageListenerResponse

        required init(response: @escaping MessageListenerResponse) {
            self.response = response
            super.init()
        }

        func messageReceived(listener: MessageListenerDelegate, type: UInt8, data: Data) {
            guard listener === self else {
                return
            }
            response(type, data)
        }
    }
}
