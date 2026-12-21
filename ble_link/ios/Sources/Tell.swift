// Tells the Mac "open" or "closed": home Wi-Fi first, Bluetooth when away.
// Shared by the app (Shortcuts actions, buttons) and the Safari extension (the fixed list of sites).
import Foundation
import WidgetKit

enum History {
    static let key = "history"
    static func add(_ line: String) {
        var all = UserDefaults.standard.stringArray(forKey: key) ?? []
        all.insert(line, at: 0)
        UserDefaults.standard.set(Array(all.prefix(50)), forKey: key)
    }
    static var all: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
}

/// At home the Mac answers on Wi-Fi at nailguard.local (fast, any iPhone), with "ok <key>": the key Bluetooth
/// messages need, kept for when the iPhone is away, then "sounded" when the phone sound played while that app was open.
func tellMacOverWiFi(_ state: String) async -> (ok: Bool, sounded: Bool) {
    guard let url = URL(string: "http://nailguard.local:8765/phone?state=\(state)") else { return (false, false) }
    var req = URLRequest(url: url)
    req.timeoutInterval = 3
    do {
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return (false, false) }
        let words = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace)
        if words.count >= 2, words[0] == "ok" { UserDefaults.standard.set(String(words[1]), forKey: macKeyName) }
        return (true, words.contains("sounded"))
    } catch {
        return (false, false)
    }
}

/// The phone sound played (Or 12-16: the widget did not follow it). The Mac saves the new count to iCloud ~2 s after
/// it (Store.cloudSoon); iOS holds back iCloud's push to this app (measured 12-16: 3 saves, no push in 3 min), so
/// the widget is told to read again here, once the save has landed.
func redrawWidgetSoon() async {
    try? await Task.sleep(for: .seconds(5))
    WidgetCenter.shared.reloadAllTimelines()
}

func tellMac(_ state: String, from source: String) async -> String {
    let start = Date()
    let time = start.formatted(date: .omitted, time: .standard)
    var sounded = false
    do {
        let path: String
        let away = UserDefaults.standard.bool(forKey: "testAway")  // test only: act as if not on the home Wi-Fi
        let wifi = away ? (ok: false, sounded: false) : await tellMacOverWiFi(state)
        if wifi.ok {
            sounded = wifi.sounded
            path = "wifi"
        } else {
            // Away from the home Wi-Fi: Bluetooth, the Mac must be in range (the iCloud path was removed 12-13).
            path = "bluetooth " + (try await BLEWriter().send(state, canAsk: source == "button"))
        }
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        let line = "\(time) \(state) ok, \(path), \(ms) ms (\(source))"
        UserDefaults.standard.set(Date(), forKey: "lastOk")  // the app's "Connected to your Mac"
        History.add(line)
        // Not awaited: a run held 5 s failed in Shortcuts (12-16 12:05, "The request to open dev.nailguard.link failed").
        // shortcut: iOS may suspend the app before the 5 s are up; then the widget waits for iCloud's push.
        if sounded { Task.detached { await redrawWidgetSoon() } }
        return line
    } catch {
        let line = "\(time) \(state) FAILED: \(error.localizedDescription) (\(source))"
        UserDefaults.standard.set(Date(), forKey: "lastFail")
        History.add(line)
        return line
    }
}
