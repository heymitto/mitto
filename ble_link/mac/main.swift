// The Mac half of the Bluetooth path: for an iPhone on a different Apple ID from this Mac (often a work Mac),
// and for any iPhone away from the home Wi-Fi. The Mac offers one writable value; the iPhone app's action writes
// "open" or "closed", signed with ~/nail-guard/ble_key (../BLEMessage.swift; the guard makes the key, the app gets
// it over the home Wi-Fi). An unsigned, repeated or out-of-date message is dropped, so a stranger's device in range
// can neither start nor stop the phone sound (audit 12-13, 12-14). Each message is passed to the guard at
// 127.0.0.1:8765 (source=ble) and logged with its delay.
// Runs at login (dev.nailguard.ble). Test use: BLEReceiver <seconds> stops after <seconds>.
// Lock check: once ble_pair.py has saved your iPhone's short hash to ~/nail-guard/ble_phone, it also listens to that
// iPhone's own Bluetooth status (Nearby Info) and tells the guard "locked" when its screen goes off (repeated every
// 20 s while it stays off) and "unlocked" when it is unlocked and in use (a lit lock screen is neither). Every other device is ignored and never logged.
// Known limit: an iPhone on the SAME Apple ID was dropped by macOS in the 12-10 pilot ("No security keys found"); the iCloud
// path that covered it was removed 12-13 (its relay was not running). At home the Wi-Fi path covers every iPhone.
import Cocoa
import CoreBluetooth
import CryptoKit

let SERVICE = CBUUID(string: "4EB2B567-FA45-4379-8794-B7DB27E236AA")
let VALUE = CBUUID(string: "808F2831-3D50-45B7-8E84-2486B5A1781A")

func log(_ s: String) { print("\(Date()) \(s)"); fflush(stdout) }

let keyFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("nail-guard/ble_key")
/// Read at every message, so a new key needs no restart. nil: no key yet, nothing is accepted.
func currentKey() -> String? {
    (try? String(contentsOf: keyFile, encoding: .utf8)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .flatMap { $0.isEmpty ? nil : $0 }
}

func tellGuard(_ state: String) {
    var req = URLRequest(url: URL(string: "http://127.0.0.1:8765/phone?state=\(state)&source=ble")!)
    req.timeoutInterval = 2
    URLSession.shared.dataTask(with: req) { _, resp, err in
        let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
        if code != 200 { log("guard answered \(code) \(err?.localizedDescription ?? "")") }
    }.resume()
}

final class Receiver: NSObject, CBPeripheralManagerDelegate {
    var manager: CBPeripheralManager!
    override init() {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }
    func peripheralManagerDidUpdateState(_ p: CBPeripheralManager) {
        switch p.state {
        case .poweredOn:
            // No encryption: on a different Apple ID it would make both devices ask to pair.
            let value = CBMutableCharacteristic(type: VALUE, properties: [.write], value: nil, permissions: [.writeable])
            let service = CBMutableService(type: SERVICE, primary: true)
            service.characteristics = [value]
            p.removeAllServices()
            p.add(service)
        case .unauthorized:
            log("Bluetooth not allowed: System Settings > Privacy & Security > Bluetooth")
            exit(3)
        case .poweredOff:
            log("Bluetooth is off")
        default:
            break
        }
    }
    func peripheralManager(_ p: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { log("could not add the service: \(error)"); exit(4) }
        p.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [SERVICE], CBAdvertisementDataLocalNameKey: "NailGuard"])
    }
    func peripheralManagerDidStartAdvertising(_ p: CBPeripheralManager, error: Error?) {
        if let error { log("could not advertise: \(error)"); exit(5) }
        log("listening")
    }
    var lastMs = 0.0  // newest message taken: the same message sent again is dropped
    func peripheralManager(_ p: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        let now = Date().timeIntervalSince1970
        for r in requests {
            guard r.characteristic.uuid == VALUE, let data = r.value,
                  let text = String(data: data, encoding: .utf8) else { continue }
            switch check(text, key: currentKey(), now: now, after: lastMs) {
            case .drop(let why): log(why)
            case .ok(let state, let ms):
                lastMs = ms
                log("\(state) via bluetooth, \(Int(now * 1000 - ms)) ms")
                tellGuard(state)
            }
        }
        p.respond(to: requests[0], withResult: .success)
    }
}

func shortHash(_ id: UUID) -> String {  // the same hash ble_pair.py saved (via BLEProbe)
    SHA256.hash(data: Data(id.uuidString.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
}

final class LockWatch: NSObject, CBCentralManagerDelegate {
    var central: CBCentralManager!
    let mine: String
    var reported: Bool? = nil      // last screen state told to the guard (true = on)
    var run = 0                    // readings in a row that differ from `reported`
    var lastHeard = Date.distantPast
    var any = 0, ours = 0          // counts only, for one health line 30 s after start
    init(mine: String) {
        self.mine = mine
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        // Say the state again every 20 s while the phone is heard: the guard forgets it after 60 s of silence
        // (the phone left with you), so a stuck state never lasts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            log("lock check: \(self.any) status signals heard in 30 s, \(self.ours) from your iPhone")
        }
        // The guard's camera is off while the screens sleep, the Mac is locked or the screen saver runs, so no
        // phone sound can play: stop listening then too (battery), and start again when the camera can.
        let ws = NSWorkspace.shared.notificationCenter, dn = DistributedNotificationCenter.default()
        for (n, c) in [(NSWorkspace.screensDidSleepNotification, ws), (NSWorkspace.screensDidWakeNotification, ws)] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in
                self?.idle(n == NSWorkspace.screensDidSleepNotification ? "asleep" : nil, key: "screen") }
        }
        for (name, why) in [("com.apple.screenIsLocked", "locked"), ("com.apple.screenIsUnlocked", nil),
                            ("com.apple.screensaver.didstart", "screen saver"), ("com.apple.screensaver.didstop", nil)] {
            let key = name.contains("saver") ? "saver" : "lock"
            dn.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                self?.idle(why, key: key) }
        }
        Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            if let on = self.reported, Date().timeIntervalSince(self.lastHeard) < 20 { tellGuard(on ? "unlocked" : "locked") }
        }
    }
    var paused: [String: String] = [:]   // why listening is off: screen / lock / saver -> reason
    func idle(_ why: String?, key: String) {
        let was = paused.isEmpty
        if let why = why { paused[key] = why } else { paused[key] = nil }
        if was && !paused.isEmpty {
            central.stopScan(); reported = nil; run = 0
            log("lock check paused: Mac \(why ?? "")")
        } else if !was && paused.isEmpty { scan() }
    }
    func scan() {
        guard central.state == .poweredOn, paused.isEmpty else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        log("lock check on")
    }
    func centralManagerDidUpdateState(_ c: CBCentralManager) { scan() }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData ad: [String: Any], rssi: NSNumber) {
        guard let m = ad[CBAdvertisementDataManufacturerDataKey] as? Data, m.count >= 5,
              m[m.startIndex] == 0x4C, m[m.startIndex + 1] == 0x00 else { return }
        any += 1
        guard shortHash(p.identifier) == mine else { return }
        ours += 1
        let b = [UInt8](m)
        var i = 2
        while i + 2 < b.count {
            let type = b[i], len = Int(b[i + 1])
            // Bit 0x40 = screen on. Pilot 12-10: off 0x3d, lock screen lit 0x79, in use 0x75; 12-11: off 0x37/0x3f,
            // in use 0x73/0x7f. A lit lock screen (low half 9) is neither: a notification must not reopen an app.
            if type == 0x10 && len >= 1 {
                let st = b[i + 2]
                if st & 0x40 == 0 { seen(on: false) } else if st & 0x0F != 0x09 { seen(on: true) }
            }
            i += 2 + len
        }
    }
    func seen(on: Bool) {
        lastHeard = Date()
        run = (on == reported) ? 0 : run + 1
        // Screen off counts at the first reading: in the pilot no stray "off" came while the phone was in use, and
        // a late stop is the beeping Or hates (12-11). Screen on needs two in a row.
        guard run >= (on ? 2 : 1) else { return }
        reported = on; run = 0
        log(on ? "iPhone screen on" : "iPhone screen off")
        tellGuard(on ? "unlocked" : "locked")
    }
}

// One copy only. launchctl kickstart stops `open`, not this app, so old copies piled up (12-11: four), and with
// another copy running macOS gave this one 0 scan results.
for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    where other.processIdentifier != getpid() {
    log("stopping an old copy")
    other.forceTerminate()
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // .prohibited got no scan results (12-11: 0 in 30 s)
let receiver = Receiver()
let phoneFile = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("nail-guard/ble_phone")
let watch = (try? String(contentsOf: phoneFile, encoding: .utf8))
    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : LockWatch(mine: $0) }
if CommandLine.arguments.count == 2, let s = Double(CommandLine.arguments[1]) {
    DispatchQueue.main.asyncAfter(deadline: .now() + s) { log("time is up"); exit(0) }
}
app.run()
