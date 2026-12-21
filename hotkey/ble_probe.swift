// Bluetooth pilot (plan Part 1c step 1): does this Mac see an iPhone's "Nearby Info" status?
// Writes one CSV row per Apple advert that carries Nearby Info (type 0x10) or Handoff (0x0C):
//   epoch seconds, device (a short hash of the Mac's per-device id, never an address or a name),
//   signal strength, message type, status byte. Nothing else from the advert is kept.
// Usage: BLEProbe.app/Contents/MacOS/BLEProbe <out.csv> <seconds>
import Cocoa
import CoreBluetooth
import CryptoKit

let args = CommandLine.arguments
guard args.count == 3, let seconds = Double(args[2]) else {
    FileHandle.standardError.write("usage: BLEProbe <out.csv> <seconds>\n".data(using: .utf8)!)
    exit(2)
}
let outPath = args[1]
guard FileManager.default.createFile(atPath: outPath, contents: "t,device,rssi,type,status\n".data(using: .utf8)),
      let out = FileHandle(forWritingAtPath: outPath) else {
    FileHandle.standardError.write("cannot write \(outPath)\n".data(using: .utf8)!)
    exit(1)
}
out.seekToEndOfFile()
let start = Date()

func shortHash(_ id: UUID) -> String {
    SHA256.hash(data: Data(id.uuidString.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
}

final class Probe: NSObject, CBCentralManagerDelegate {
    var central: CBCentralManager!
    var rows = 0
    let out: FileHandle, start: Date
    init(out: FileHandle, start: Date) {
        self.out = out; self.start = start
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn:
            c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            print("scanning")
        case .unauthorized:
            print("Bluetooth permission refused: System Settings > Privacy & Security > Bluetooth"); exit(3)
        case .poweredOff:
            print("Bluetooth is off"); exit(3)
        case .unsupported:
            print("Bluetooth not supported"); exit(3)
        default:
            break
        }
    }
    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData ad: [String: Any], rssi: NSNumber) {
        guard let m = ad[CBAdvertisementDataManufacturerDataKey] as? Data, m.count >= 4,
              m[m.startIndex] == 0x4C, m[m.startIndex + 1] == 0x00 else { return }
        let b = [UInt8](m)
        var i = 2
        while i + 1 < b.count {
            let type = b[i], len = Int(b[i + 1])
            let body = i + 2
            if (type == 0x10 || type == 0x0C) && len >= 1 && body < b.count {
                let t = String(format: "%.2f", Date().timeIntervalSince1970)
                out.write("\(t),\(shortHash(p.identifier)),\(rssi),\(String(format: "%02x", type)),\(String(format: "%02x", b[body]))\n".data(using: .utf8)!)
                rows += 1
            }
            i = body + len
        }
    }
}

let probe = Probe(out: out, start: start)
DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
    out.closeFile()
    print("done: \(probe.rows) rows")
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.run()
