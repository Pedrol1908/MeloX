import Foundation
@preconcurrency import CoreBluetooth
import ExternalAccessory

/// One short-lived read for the selected audio route. Never scan for nearby
/// devices, change the audio session, or use the only peripheral as a guess.
@MainActor
final class HeadphoneModelReader: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    private static let information = CBUUID(string: "180A")
    private static let modelNumber = CBUUID(string: "2A24")
    private static let productID = CBUUID(string: "2A50")

    private var route: AudioOutputPort?
    private var completion: ((String) -> Void)?
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var pending: Set<CBUUID> = []
    private var model: String?
    private var timeout: Task<Void, Never>?
    private var lastAttempt: (uid: String, name: String, time: TimeInterval)?

    func identify(_ port: AudioOutputPort, completion: @escaping (String) -> Void) {
        guard port.isBluetooth, !port.uid.isEmpty, !port.name.isEmpty, port.cachedSymbol() == nil else {
            cancel()
            return
        }
        if let route, route.uid == port.uid, route.name == port.name { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let lastAttempt, lastAttempt.uid == port.uid, lastAttempt.name == port.name,
           now - lastAttempt.time < 20 { return }
        cancel()
        route = port
        self.completion = completion
        requestModel(for: port)
    }

    private func requestModel(for port: AudioOutputPort) {
        #if !targetEnvironment(simulator)
        // Only accessories that iOS makes available to this app are visible here.
        if let accessory = HeadphoneIdentity.uniqueMatch(
            in: EAAccessoryManager.shared().connectedAccessories, routeUID: port.uid, routeName: port.name,
            identifier: { _ in "" }, name: { $0.name }
        ), AudioOutputPort.recognizedSymbol(accessory.modelNumber) != nil {
            finish(accessory.modelNumber)
            return
        }

        guard CBManager.authorization != .denied, CBManager.authorization != .restricted else {
            cancel()
            return
        }
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionShowPowerAlertKey: false
        ])
        #else
        cancel()
        #endif
    }

    func cancel() {
        lastAttempt = nil
        reset()
    }

    private func reset() {
        timeout?.cancel()
        timeout = nil
        central?.delegate = nil
        peripheral?.delegate = nil
        if let peripheral, let central, central.state == .poweredOn {
            // Release only our local GATT connection. The system owns audio playback.
            central.cancelPeripheralConnection(peripheral)
        }
        peripheral = nil
        central = nil
        pending.removeAll()
        model = nil
        route = nil
        completion = nil
    }

    private func isCurrent(_ port: AudioOutputPort) -> Bool {
        let outputs = AudioOutputPort.current
        return outputs.count == 1 && outputs[0].uid == port.uid && outputs[0].isBluetooth
            && outputs[0].name == port.name
    }

    private func finish(_ result: String? = nil) {
        let port = route
        let callback = completion
        let resolved = result ?? model
        reset()
        guard let port, isCurrent(port), let resolved, let symbol = port.recordModel(resolved) else { return }
        callback?(symbol)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central, let route else { return }
        if central.state == .unknown || central.state == .resetting { return }
        guard central.state == .poweredOn, isCurrent(route) else { cancel(); return }
        guard peripheral == nil else { return }
        lastAttempt = (route.uid, route.name, ProcessInfo.processInfo.systemUptime)
        let connected = central.retrieveConnectedPeripherals(withServices: [Self.information])
        guard let device = HeadphoneIdentity.uniqueMatch(
            in: connected, routeUID: route.uid, routeName: route.name,
            identifier: { $0.identifier.uuidString }, name: { $0.name }
        ) else { finish(); return }

        peripheral = device
        device.delegate = self
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            self?.finish()
        }
        central.connect(device, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === self.peripheral else { return }
        guard let route, isCurrent(route) else { cancel(); return }
        peripheral.discoverServices([Self.information])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard central === self.central, peripheral === self.peripheral else { return }
        finish()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === self.central, peripheral === self.peripheral else { return }
        finish()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.information })
        else { finish(); return }
        peripheral.discoverCharacteristics([Self.modelNumber, Self.productID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === self.peripheral, service.uuid == Self.information else { return }
        guard error == nil else { finish(); return }
        for item in service.characteristics ?? [] where item.properties.contains(.read) {
            guard item.uuid == Self.modelNumber || item.uuid == Self.productID,
                  pending.insert(item.uuid).inserted else { continue }
            peripheral.readValue(for: item)
        }
        if pending.isEmpty { finish() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor item: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, pending.remove(item.uuid) != nil else { return }
        if error == nil, let value = item.value {
            if item.uuid == Self.productID, let product = HeadphoneIdentity.productModel(value) {
                finish(product)
                return
            }
            if item.uuid == Self.modelNumber { model = HeadphoneIdentity.modelNumber(value) }
        }
        if pending.isEmpty { finish() }
    }
}
