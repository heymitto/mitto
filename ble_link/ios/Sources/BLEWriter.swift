// Sends one message to the Mac over Bluetooth and returns how long it took.
// Fast path: the Mac seen last time is reconnected by its id (no scan, works in the background).
// Slow path: scan for the Mitto service only (background scans must name a service).
import CoreBluetooth
import Foundation

let SERVICE = CBUUID(string: "4EB2B567-FA45-4379-8794-B7DB27E236AA")
let VALUE = CBUUID(string: "808F2831-3D50-45B7-8E84-2486B5A1781A")
private let KNOWN_MAC = "knownMac"
/// The Mac's Bluetooth key: the Mac sends it in its answer over the home Wi-Fi; its receiver drops a message without it.
let macKeyName = "macKey"

enum LinkError: LocalizedError {
    case bluetooth(String), timeout(String), failed(String)
    var errorDescription: String? {
        switch self {
        case .bluetooth(let s): return "Bluetooth: \(s)"
        case .timeout(let step): return "No answer from the Mac (stuck at: \(step))"
        case .failed(let s): return s
        }
    }
}

final class BLEWriter: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private let queue = DispatchQueue(label: "ble")
    private var central: CBCentralManager!
    private var mac: CBPeripheral?
    private var payload = Data()
    private var step = "starting Bluetooth"
    private var done: ((Result<String, Error>) -> Void)?
    private var path = ""

    /// Returns "fast" or "scan", the path that reached the Mac.
    /// `canAsk`: true only from the app's own screen, where iOS can show the Bluetooth question.
    func send(_ state: String, canAsk: Bool = false, timeout: TimeInterval = 6) async throws -> String {
        // In the background iOS cannot show the Bluetooth question, so the run would hang until the timeout.
        let auth = CBManager.authorization
        guard auth == .allowedAlways || (canAsk && auth == .notDetermined) else {
            throw LinkError.bluetooth("not allowed yet: open Mitto once and tap Allow")
        }
        guard let key = UserDefaults.standard.string(forKey: macKeyName) else {
            throw LinkError.failed("no Mac key yet: open an app once at home, on the same Wi-Fi as the Mac")
        }
        let ms = Int(Date().timeIntervalSince1970 * 1000)
        payload = Data(signedMessage(state, ms: ms, key: key).utf8)  // ../BLEMessage.swift: the key never travels
        return try await withCheckedThrowingContinuation { cont in
            queue.async {
                self.done = { result in cont.resume(with: result) }
                self.central = CBCentralManager(delegate: self, queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    self.finish(.failure(LinkError.timeout(self.step)))
                }
            }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let done else { return }
        self.done = nil
        if central.isScanning { central.stopScan() }
        if let mac { central.cancelPeripheralConnection(mac) }
        done(result)
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            if let s = UserDefaults.standard.string(forKey: KNOWN_MAC), let id = UUID(uuidString: s),
               let p = c.retrievePeripherals(withIdentifiers: [id]).first {
                path = "fast"
                connect(p)
            } else if let p = c.retrieveConnectedPeripherals(withServices: [SERVICE]).first {
                // An iPhone on the same Apple ID as the Mac already holds a system link to it.
                path = "linked"
                connect(p)
            } else {
                path = "scan"
                step = "looking for the Mac"
                c.scanForPeripherals(withServices: [SERVICE])
            }
        case .unauthorized: finish(.failure(LinkError.bluetooth("not allowed for Mitto")))
        case .poweredOff: finish(.failure(LinkError.bluetooth("off")))
        case .unsupported: finish(.failure(LinkError.bluetooth("unsupported")))
        default: break
        }
    }

    private func connect(_ p: CBPeripheral) {
        step = "connecting"
        mac = p
        p.delegate = self
        central.connect(p)
    }

    private var seen: [UUID: String] = [:]
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? "no name"
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? false
        seen[p.identifier] = "\(name) \(rssi)dBm conn=\(connectable) id=\(p.identifier.uuidString.prefix(4))"
        step = "seen \(seen.count): " + seen.values.joined(separator: "; ")
        guard connectable, mac == nil else { return }
        c.stopScan()
        connect(p)
        step = "connecting to \(name) at \(rssi) dBm, " + step
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        step = "finding the Mitto service"
        p.discoverServices([SERVICE])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if path == "fast" {
            // The Mac's id changed: forget it and scan.
            UserDefaults.standard.removeObject(forKey: KNOWN_MAC)
            path = "scan"
            step = "looking for the Mac"
            c.scanForPeripherals(withServices: [SERVICE])
        } else {
            finish(.failure(LinkError.failed("could not connect: \(error?.localizedDescription ?? "no reason given")")))
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == SERVICE }) else {
            return finish(.failure(LinkError.failed("the Mac is not running the receiver")))
        }
        step = "finding the value"
        p.discoverCharacteristics([VALUE], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let v = s.characteristics?.first(where: { $0.uuid == VALUE }) else {
            return finish(.failure(LinkError.failed("the Mac's receiver is an old version")))
        }
        step = "writing"
        p.writeValue(payload, for: v, type: .withResponse)
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor v: CBCharacteristic, error: Error?) {
        if let error { return finish(.failure(LinkError.failed("write refused: \(error.localizedDescription)"))) }
        UserDefaults.standard.set(p.identifier.uuidString, forKey: KNOWN_MAC)
        finish(.success(path))
    }
}
