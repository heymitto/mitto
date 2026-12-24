// What the menu, the cue and Settings show. The guard (Python) does the watching; it reads settings.json
// and tells this app what happens on lines that start with "@ui" (see nail_guard.py ui()).
import AVFoundation
import CloudKit
import CryptoKit
import ServiceManagement
import SwiftUI
import UserNotifications
import WidgetKit

/// The packed app (tools/pack.sh) carries the guard and its own Python in Resources; a plain build uses ~/nail-guard.
let packedGuard = Bundle.main.resourceURL.map { $0.appendingPathComponent("guard") }
    .flatMap { FileManager.default.fileExists(atPath: $0.path + "/nail_guard.py") ? $0.path + "/" : nil }
/// The guard's code: read only.
let codeFolder = packedGuard ?? NSHomeDirectory() + "/nail-guard/"
/// The Python that runs it.
let python = packedGuard.map { $0 + "../python/bin/python3" } ?? codeFolder + ".venv/bin/python"
/// Your settings, counts, keys and sounds (the guard gets it as NAILGUARD_HOME).
let folder: String = {
    guard packedGuard != nil else { return codeFolder }
    let f = NSHomeDirectory() + "/Library/Application Support/Mitto/"
    let old = NSHomeDirectory() + "/Library/Application Support/My Guardian Angel"  // the name until 12-21: keep its data
    if !FileManager.default.fileExists(atPath: f) && FileManager.default.fileExists(atPath: old) {
        try? FileManager.default.moveItem(atPath: old, toPath: String(f.dropLast()))
    }
    try? FileManager.default.createDirectory(atPath: f, withIntermediateDirectories: true)
    return f
}()
/// What every Python run from this app needs: its data folder and its Python.
/// Every Python this app starts: -E ignores PYTHON* values, -s your own site folder, -B writes nothing beside the code.
let pythonFlags = ["-E", "-s", "-B"]
func guardEnvironment() -> [String: String] {
    cleanEnvironment(ProcessInfo.processInfo.environment).merging(["NAILGUARD_HOME": folder, "NAILGUARD_PYTHON": python]) { $1 }
}

final class Store: ObservableObject {
    static let shared = Store()
    static let settingsURL = URL(fileURLWithPath: folder + "settings.json")
    static let pausedPath = folder + "paused"

    @Published var running = false
    @Published var failedStarts = 0  // runs in a row that stopped before watching; reset by the first "@ui" line
    @Published var failReason = ""  // GuardRunner.reason, shown after 2 failed starts
    @Published var watching = false
    @Published var offReason: String?
    @Published var paused = FileManager.default.fileExists(atPath: Store.pausedPath) { didSet { publishToday() } }
    @Published var pausedUntil: Date? = UserDefaults.standard.object(forKey: "pausedUntil") as? Date { didSet { publishToday() } }
    @Published var postureSaved = FileManager.default.fileExists(atPath: folder + "posture.json") { didSet { publishToday() } }
    @Published var days: [String: [String: Int]] = UserDefaults.standard.dictionary(forKey: "days") as? [String: [String: Int]] ?? [:]
    /// The time of each sound, by day and habit ("usual" in the menu: the top line and the bars). A day gets a key the
    /// first time the guard watches on it, so a quiet watched day counts as quiet, not as missing.
    @Published var times: [String: [String: [Double]]] =
        UserDefaults.standard.dictionary(forKey: "soundTimes") as? [String: [String: [Double]]] ?? [:]
    /// Settings › General › Menu bar icon (Or 12-18: ten marks in a dropdown).
    /// How the menu bar icon shows a pause (Or 12-20 "an indicator that people could choose"): faded | time | sign.
    @Published var pauseMark = UserDefaults.standard.string(forKey: "pauseMark") ?? "time" {
        didSet { UserDefaults.standard.set(pauseMark, forKey: "pauseMark") }
    }
    /// The time left of a timed pause, for the menu bar ("14m", "2h 05m"); nil when not paused or paused with no end.
    @Published var pauseLeft: String?
    /// Posture saving (Settings › Posture): the press is waiting for a still face; it ended with nothing saved;
    /// and why a saved posture stopped fitting ("camera", "moved"), written by the guard.
    @Published var calibrating = false
    @Published var postureMissed = false
    @Published var postureStale: String?
    @Published var menuMark = Mark.Style(rawValue: UserDefaults.standard.string(forKey: "menuMark") ?? "") ?? .wings {
        didSet { UserDefaults.standard.set(menuMark.rawValue, forKey: "menuMark") }
    }
    /// Settings › General: the menu's bar per habit, today against your usual (Or 12-16: "build", with a way to remove it).
    @Published var showUsual = UserDefaults.standard.object(forKey: "showUsual") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showUsual, forKey: "showUsual") }
    }
    @Published var settings: GuardSettings { didSet { if settings != oldValue { applyLook(); save(); publishToday(); syncPhoneSoon() } } }
    /// Appearance (Or 12-20): the colour and System | Light | Dark, for every window of the app. Previews keep their own mode.
    func applyLook() {
        Accent.now = Accent(rawValue: settings.accent ?? "") ?? .violet
        guard AppDelegate.preview == nil else { return }
        NSApp.appearance = settings.theme == "dark" ? NSAppearance(named: .darkAqua) : settings.theme == "light" ? NSAppearance(named: .aqua) : nil
    }

    private init() {
        if let data = try? Data(contentsOf: Store.settingsURL),
           let s = try? JSONDecoder().decode(GuardSettings.self, from: data) {
            settings = s
        } else {
            settings = GuardSettings()
            save()  // first start: the cue comes on (no file = the guard's old sound-only timing)
        }
        if let a = ProcessInfo.processInfo.environment["NAILGUARD_ACCENT"], AppDelegate.preview != nil { settings.accent = a }  // test only
        Accent.now = Accent(rawValue: settings.accent ?? "") ?? .violet
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        if AppDelegate.preview != nil { previewTimes() }
        guard AppDelegate.preview == nil else { return }
        if packedGuard != nil && Store.firstRun { setOpenAtLogin(true) }  // it watches from login on, like your own setup
        UserDefaults.standard.removeObject(forKey: "times")  // the first, all-habits list of 12-16 morning; held no sounds
        countRunsOnce()
        try? FileManager.default.removeItem(atPath: Store.autoPath)  // a file left by a crash would pause for good
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                          queue: .main) { [weak self] _ in self?.checkFront() }
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.pickCamera() }
        }
        pickCamera()
        dropMissingSounds()
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in Task { await self?.syncPhone() } }  // Or 12-19 "takes about 5s, can we lower it?"
        publishToday()
    }

    // MARK: sounds of your own (a habit page › Sound › Add sound…)
    static let soundsDir = folder + "sounds/"
    static var ownSounds: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: soundsDir)) ?? []).filter { !$0.hasPrefix(".") }.sorted().map { soundsDir + $0 }
    }
    /// Plays like the guard does (alert in nail_guard.py): at most 3 s, as a sound of your own can be long.
    static func play(_ path: String) {
        guard let s = NSSound(contentsOfFile: path, byReference: true) else { return }
        s.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { s.stop() }
    }
    /// A sound deleted from the folder: back to the habit's default, so the list and the guard agree.
    func dropMissingSounds() {
        for (h, p) in settings.sounds where !FileManager.default.fileExists(atPath: p) {
            settings.sounds[h] = GuardSettings().sounds[h]
        }
    }

    // MARK: camera (Settings › General): chosen by name, handed to the guard as a number
    /// shortcut: assumes OpenCV numbers cameras in this discovery order (its AVFoundation backend lists the same two
    /// types); only one camera was on the Mac to check it. If the wrong one opens, number by OpenCV's own list instead.
    static var cameras: [String] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external], mediaType: .video,
                                         position: .unspecified).devices.map(\.localizedName)
    }
    func pickCamera() {
        let all = Store.cameras
        let i = settings.camera.flatMap { all.firstIndex(of: $0) }
        cameraMissing = settings.camera != nil && i == nil ? settings.camera : nil
        if settings.camera_index != (i ?? 0) { settings.camera_index = i ?? 0 }
    }

    // MARK: pause on its own: the guard stops while ~/nail-guard/paused_app names the app in front
    static let autoPath = folder + "paused_app"
    func checkFront() {
        let front = NSWorkspace.shared.frontmostApplication
        let name = front.flatMap { a in (settings.pauseApps ?? []).contains(a.bundleIdentifier ?? "") ? a.localizedName : nil }
        guard name != autoPausedBy else { return }
        autoPausedBy = name
        if let name { try? name.write(toFile: Store.autoPath, atomically: true, encoding: .utf8) }
        else { try? FileManager.default.removeItem(atPath: Store.autoPath) }
    }

    /// Settings › General › Reset: every setting back to its default. Counts, marks and posture stay.
    func reset() {
        settings = GuardSettings()
        keepLog = 0
        HotKeys.register()
        pickCamera()
        checkFront()
    }

    func save() {
        guard AppDelegate.preview == nil else { return }
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(settings).write(to: Store.settingsURL, options: .atomic)
        } catch {
            NSLog("nail-guard: settings not saved: \(error)")
        }
    }

    func isOn(_ h: Habit) -> Bool { settings.habits[h.rawValue] ?? true }
    var gray: Bool { true }  // Or 12-21 "whats the point of gray toggle?": gray and dim always go together
    var dim: Double { settings.safeDim }
    var screenCue: Bool { settings.parts == ["gray"] }  // gray and dim alone: it grows from the start
    var wait: Double { settings.wait ?? cueWait }
    func mix(_ h: Habit) -> String { settings.per?[h.rawValue]?.mix ?? settings.mix }
    func wait(_ h: Habit) -> Double { settings.per?[h.rawValue]?.wait ?? (h == .phone ? phoneWait : wait) }
    func once(_ h: Habit) -> Bool { settings.per?[h.rawValue]?.once ?? settings.once ?? false }
    func setPer(_ h: Habit, _ change: (inout PerHabit) -> Void) {
        var all = settings.per ?? [:]
        var p = all[h.rawValue] ?? PerHabit()
        change(&p)
        all[h.rawValue] = p
        settings.per = all
    }
    func key(_ action: String) -> Key { settings.keys?[action] ?? Key.defaults[action]! }
    func setKey(_ action: String, _ k: Key) {
        var all = settings.keys ?? Key.defaults
        all[action] = k
        settings.keys = all
        HotKeys.register()
    }
    @Published var allowedSeen = UserDefaults.standard.bool(forKey: "allowedSeen") {  // heard the allowed-apps automation once
        didSet { UserDefaults.standard.set(allowedSeen, forKey: "allowedSeen") }
    }
    @Published var phoneHeard = UserDefaults.standard.object(forKey: "phoneHeard") as? Date {  // last word from the iPhone
        didSet { UserDefaults.standard.set(phoneHeard, forKey: "phoneHeard") }
    }
    @Published var taken: Set<String> = []  // shortcuts another app (or another of ours) already holds
    @Published var faceSeen: Int?  // "@ui face N 40": frames with your face in the last 40 (nil: not watching)
    @Published var autoPausedBy: String?  // the chosen app in front now (Settings › General › Pause on its own)
    @Published var cameraMissing: String?  // the chosen camera is unplugged: the built-in one is used
    @Published var openPage: Page?  // a habit's name in the menu opens its page
    @Published var keepLog = UserDefaults.standard.integer(forKey: "keepLog") {  // days before the log is emptied; 0 = never
        didSet { UserDefaults.standard.set(keepLog, forKey: "keepLog") }  // GuardRunner reads it on the log's own thread
    }
    /// The first launch opens Settings on Fingers (flow check 12-16).
    static let firstRun: Bool = {
        let first = !UserDefaults.standard.bool(forKey: "launchedBefore")
        if AppDelegate.preview == nil { UserDefaults.standard.set(true, forKey: "launchedBefore") }
        return first && AppDelegate.preview == nil
    }()

    // MARK: open at login. The packed app is its own login item (macOS's Login Items list); your own setup keeps
    // its login agents, and launchctl's own disabled list decides (no file edits).
    static let agents = ["com.orbendavid.nail-guard-key", "dev.nailguard.ble"]
    @Published var openAtLogin = Store.readOpenAtLogin()
    static func readOpenAtLogin() -> Bool {
        if packedGuard != nil { return SMAppService.mainApp.status == .enabled }
        let out = Store.launchctl(["print-disabled", "gui/\(getuid())"])
        return !out.contains("\"\(agents[0])\" => disabled") && !out.contains("\"\(agents[0])\" => true")
    }
    func setOpenAtLogin(_ on: Bool) {
        if packedGuard != nil {
            do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch {
                NSLog("nail-guard: login item not changed: \(error)")
            }
        } else {
            for a in Store.agents { _ = Store.launchctl([on ? "enable" : "disable", "gui/\(getuid())/\(a)"]) }
        }
        openAtLogin = Store.readOpenAtLogin()
    }
    @discardableResult static func launchctl(_ args: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { NSLog("nail-guard: launchctl \(args): \(error)"); return "" }
        p.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }
    /// What a switch shows: posture is off until it has been saved (Control-Option-Command-P).
    func switchOn(_ h: Habit) -> Bool { isOn(h) && (h != .posture || postureSaved) }
    func set(_ h: Habit, _ on: Bool) { settings.habits[h.rawValue] = on }
    /// Settings › Habits: off = out of the menu and not watched; on = back in the menu and watched.
    func inMenu(_ h: Habit) -> Bool { !(settings.hidden ?? []).contains(h.rawValue) }
    func setInMenu(_ h: Habit, _ on: Bool) {
        var s = settings
        s.hidden = (s.hidden ?? []).filter { $0 != h.rawValue } + (on ? [] : [h.rawValue])
        s.habits[h.rawValue] = on
        settings = s
    }

    // MARK: counts: one run that sounds = one, however often it repeats ("@ui sound <habit> first")
    static func dayKey(_ d: Date = Date()) -> String { NailGuard.dayKey(d) }

    /// The widget's file (Shared/Today.swift): rewritten, and the widget reloaded, only when what it shows changed.
    private var lastToday: TodayFile?
    /// The iPhone widget's copy, one record in your private iCloud: saved 2 s after the last change (a save takes
    /// about 0.8 s), so two saves never land out of order; the iPhone app reads it 5 s after a phone sound (Tell.swift).
    private var cloudWork: DispatchWorkItem?
    private func cloudSoon(_ f: TodayFile) {
        cloudWork?.cancel()
        let w = DispatchWorkItem {
            let r = CKRecord(recordType: "Today", recordID: CKRecord.ID(recordName: "today"))
            r["json"] = (try? JSONEncoder().encode(f)).map { String(decoding: $0, as: UTF8.self) }
            Task {
                do {
                    let (saved, _) = try await CKContainer(identifier: TodayFile.container).privateCloudDatabase
                        .modifyRecords(saving: [r], deleting: [], savePolicy: .allKeys)
                    if case .failure(let e)? = saved.values.first { throw e }
                    await self.pushWidget()  // after the save, so the widget reads the new counts
                } catch {
                    NSLog("nail-guard: iPhone widget copy not saved: \(error)")
                }
            }
        }
        cloudWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }
    /// The phone widget, told at once (Or 12-16 "make fingers and nose update live on the phone too"): an APNs widget
    /// push, signed with the key made once on developer.apple.com: ~/nail-guard/apns.p8 and apns.json
    /// {"keyId", "teamId"}, never in the repo. With no key nothing is sent and the widget waits for iCloud as before.
    /// shortcut: development pushes only (api.sandbox), like the debug builds; a release build needs api.push.apple.com.
    private var widgetToken: String?
    private var jwt: (text: String, made: Date)?
    func pushWidget() async {
        let dir = URL(fileURLWithPath: folder)
        guard let pem = try? String(contentsOf: dir.appendingPathComponent("apns.p8"), encoding: .utf8),
              let json = try? Data(contentsOf: dir.appendingPathComponent("apns.json")),
              let cfg = try? JSONDecoder().decode([String: String].self, from: json),
              let keyId = cfg["keyId"], let teamId = cfg["teamId"],
              let key = try? P256.Signing.PrivateKey(pemRepresentation: pem) else { return }
        if widgetToken == nil {
            widgetToken = try? await CKContainer(identifier: TodayFile.container).privateCloudDatabase
                .record(for: .init(recordName: "widget-token"))["token"] as? String
        }
        guard let token = widgetToken else { return NSLog("nail-guard: no widget push address in iCloud yet") }
        if jwt == nil || Date().timeIntervalSince(jwt!.made) > 40 * 60 {  // APNs refuses a new one more often than every 20 min
            let b64 = { (d: Data) in d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
            let body = b64(Data("{\"alg\":\"ES256\",\"kid\":\"\(keyId)\"}".utf8)) + "."
                + b64(Data("{\"iss\":\"\(teamId)\",\"iat\":\(Int(Date().timeIntervalSince1970))}".utf8))
            guard let sig = try? key.signature(for: Data(body.utf8)) else { return }
            jwt = (body + "." + b64(sig.rawRepresentation), Date())
        }
        var req = URLRequest(url: URL(string: "https://api.sandbox.push.apple.com/3/device/\(token)")!)
        req.httpMethod = "POST"
        req.setValue("bearer \(jwt!.text)", forHTTPHeaderField: "authorization")
        req.setValue("widgets", forHTTPHeaderField: "apns-push-type")
        req.setValue("dev.nailguard.link.push-type.widgets", forHTTPHeaderField: "apns-topic")
        req.httpBody = Data("{\"aps\":{\"content-changed\":true}}".utf8)
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            NSLog("nail-guard: widget push \(code) \(String(decoding: data, as: UTF8.self))")
            if code == 400 || code == 410 { widgetToken = nil }  // a new address: read it again next time
            if code == 403 { jwt = nil }
        } catch {
            NSLog("nail-guard: widget push failed: \(error.localizedDescription)")
        }
    }

    func publishToday() {
        guard AppDelegate.preview == nil, let url = TodayFile.url else { return }
        let shown = Habit.allCases.filter(inMenu)
        let f = TodayFile(day: Store.dayKey(), counts: days[Store.dayKey()] ?? [:], shown: shown.map(\.rawValue),
                          on: shown.filter(switchOn).map(\.rawValue),
                          week: Dictionary(uniqueKeysWithValues: Habit.allCases.map { ($0.rawValue, week($0) ?? 0) }),
                          lastWeek: Habit.allCases.contains { week($0, weeksAgo: 1) != nil }
                              ? Dictionary(uniqueKeysWithValues: Habit.allCases.map { ($0.rawValue, week($0, weeksAgo: 1) ?? 0) }) : nil,
                          paused: paused, until: paused ? pausedUntil : nil)
        guard f != lastToday else { return }
        do {
            try JSONEncoder().encode(f).write(to: url, options: .atomic)
            lastToday = f
            WidgetCenter.shared.reloadAllTimelines()
            cloudSoon(f)
        } catch {
            NSLog("nail-guard: widget file not saved: \(error)")
        }
    }
    func today(_ h: Habit) -> Int { days[Store.dayKey()]?[h.rawValue] ?? 0 }
    func week(_ h: Habit, weeksAgo: Int = 0) -> Int? {
        let cal = Calendar.current
        var total = 0, seen = false
        for i in (weeksAgo * 7)..<(weeksAgo * 7 + 7) {
            guard let d = cal.date(byAdding: .day, value: -i, to: Date()), let day = days[Store.dayKey(d)] else { continue }
            seen = true
            total += day[h.rawValue] ?? 0
        }
        return seen ? total : nil
    }
    private func count(_ h: String) {
        let k = Store.dayKey()
        days[k, default: [:]][h, default: 0] += 1
        times[k, default: [:]][h, default: []].append(Date().timeIntervalSince1970)
        let keep = Set((0..<15).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }.map { Store.dayKey($0) })
        days = days.filter { keep.contains($0.key) }
        times = times.filter { keep.contains($0.key) }
        UserDefaults.standard.set(days, forKey: "days")
        UserDefaults.standard.set(times, forKey: "soundTimes")
        publishToday()
    }
    /// Before 12-18 every repeat beep was counted. Once, fold the stored repeats into their run, so "usual" and "last
    /// week" compare like with like instead of making every day look quieter for two weeks.
    private func countRunsOnce() {
        guard !UserDefaults.standard.bool(forKey: "countsPerRun") else { return }
        for (day, habits) in times {
            for (h, ts) in habits {
                let runs = Store.runs(ts, gap: h == "posture" ? 31 : 1.6)
                days[day]?[h] = max(0, (days[day]?[h] ?? 0) - (ts.count - runs.count))
                times[day]?[h] = runs
            }
        }
        UserDefaults.standard.set(days, forKey: "days")
        UserDefaults.standard.set(times, forKey: "soundTimes")
        UserDefaults.standard.set(true, forKey: "countsPerRun")
        publishToday()
    }
    /// The first sound of each run: a sound within `gap` s of the one before belongs to the same run (repeats come every
    /// 1 s, posture every 30 s; a new run needs the hand away, a new hold and the wait, at least about 2 s).
    static func runs(_ ts: [Double], gap: Double) -> [Double] {
        var out: [Double] = [], last = -Double.infinity
        for t in ts.sorted() { if t - last > gap { out.append(t) }; last = t }
        return out
    }
    var todayTotal: Int { Habit.allCases.reduce(0) { $0 + today($1) } }

    /// Sounds by this time of day, averaged over the past watched days; nil until 3 such days exist.
    /// One habit, or all of them when h is nil.
    func usualByNow(_ h: Habit? = nil, _ now: Date = Date()) -> Double? {
        let cal = Calendar.current
        let secs = now.timeIntervalSince(cal.startOfDay(for: now))
        let past = times.filter { $0.key != Store.dayKey(now) }.values
        guard past.count >= 3 else { return nil }
        let n = past.map { day in (h.map { day[$0.rawValue] ?? [] } ?? day.values.flatMap { $0 }).filter { t in
            let d = Date(timeIntervalSince1970: t)
            return d.timeIntervalSince(cal.startOfDay(for: d)) <= secs
        }.count }
        return Double(n.reduce(0, +)) / Double(past.count)
    }

    /// -1 quieter, 0 about the same, 1 busier: a quarter and at least 2 sounds apart, so one sound never flips it.
    static func trend(_ n: Double, _ usual: Double) -> Int { NailGuard.trend(n, usual) }

    /// The menu's top line while watching (look board, calm): a sentence, then the count under it.
    func todayLine() -> (title: String, count: String?) {
        let n = todayTotal
        let count = n == 1 ? "Caught once today" : "Caught \(n) times today"
        if n == 0 { return ("Quiet so far today", nil) }
        guard let u = usualByNow() else { return (count, nil) }
        return (["Quieter than usual", "About as usual", "Busier than usual"][Store.trend(Double(n), u) + 1], count)
    }

    /// Preview only: a day of sounds and 4 past days, so the captures show the sentence.
    private func previewTimes() {
        assert(Store.trend(0, 4) == -1 && Store.trend(4, 4) == 0 && Store.trend(9, 4) == 1 && Store.trend(1, 0) == 0)
        let day = Calendar.current.startOfDay(for: Date())
        let h = [9.6, 10.1, 10.2, 12.0, 13.4, 13.5, 15.1, 16.0, 16.4].map { day.addingTimeInterval($0 * 3600).timeIntervalSince1970 }
        times[Store.dayKey()] = ["fingers": h.filter { $0 < Date().timeIntervalSince1970 }]
        for i in 1...4 {  // each past day: fingers every half hour from 9:00, nose every 2 hours, no phone
            let d = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: -i, to: Date())!)
            let at = { (step: Double, n: Int) in (0..<n).map { d.addingTimeInterval(9 * 3600 + Double($0) * step).timeIntervalSince1970 } }
            times[Store.dayKey(d)] = ["fingers": at(1800, 20), "nose": at(7200, 6), "phone": []]
        }
    }

    // MARK: pause (the guard turns the camera off while ~/nail-guard/paused exists)
    func pause(for seconds: TimeInterval?) {
        FileManager.default.createFile(atPath: Store.pausedPath, contents: nil)
        if seconds != nil {  // asked here, the first time a pause has an end: it says "Watching again" then
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        }
        pausedUntil = seconds.map { Date().addingTimeInterval($0) }
        UserDefaults.standard.set(pausedUntil, forKey: "pausedUntil")
        tick()
    }
    /// The two marking keys are for the maker's Mac only (Or 12-20 "Hide for strangers"): there a marks folder exists.
    static let marking = FileManager.default.fileExists(atPath: folder + "marks")
    /// 14m, 2h 05m: the menu bar's countdown, rounded up so it never says 0m while paused.
    static func short(_ t: TimeInterval) -> String {
        let m = Int((t / 60).rounded(.up))
        return m < 60 ? "\(m)m" : String(format: "%dh %02dm", m / 60, m % 60)
    }
    func pauseUntilTomorrow() { pause(for: nextMorning().timeIntervalSinceNow) }
    func resume() {
        try? FileManager.default.removeItem(atPath: Store.pausedPath)
        pausedUntil = nil
        UserDefaults.standard.removeObject(forKey: "pausedUntil")
        tick()
    }

    private func tick() {
        let fm = FileManager.default
        if let until = pausedUntil, until <= Date() { resume(); watchingAgain(); return }
        let p = fm.fileExists(atPath: Store.pausedPath)
        if p != paused { paused = p }
        if !p && pausedUntil != nil { pausedUntil = nil; UserDefaults.standard.removeObject(forKey: "pausedUntil") }
        let left = p ? pausedUntil.map { Store.short(max(0, $0.timeIntervalSinceNow)) } : nil
        if left != pauseLeft { pauseLeft = left }
        let stale = (try? String(contentsOfFile: folder + "posture_stale", encoding: .utf8))
        if stale != postureStale { postureStale = stale }
        let ps = fm.fileExists(atPath: folder + "posture.json") && stale == nil
        if ps != postureSaved { postureSaved = ps }
        let cal = fm.fileExists(atPath: folder + "calibrate")
        if cal != calibrating {
            if !cal {  // the guard took the press: saved (Tink) or dropped after 15 s with no still face
                let at = (try? fm.attributesOfItem(atPath: folder + "posture.json")[.modificationDate]) as? Date
                postureMissed = at.map { Date().timeIntervalSince($0) > 5 } ?? true
                if postureMissed { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.postureMissed = false } }
            }
            calibrating = cal
        }
    }

    /// A silent notification when a timed pause ends by itself.
    private func watchingAgain() {
        let c = UNMutableNotificationContent()
        c.title = "Watching again"
        c.body = "Your pause is over."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "resume", content: c, trigger: nil))
    }

    // MARK: lines from the guard
    func handle(_ line: String) {
        let w = line.split(separator: " ").map(String.init)
        guard w.count >= 2, w[0] == "@ui" else { return }
        switch w[1] {
        case "state" where w.count >= 3:
            watching = w[2] == "on"
            offReason = watching ? nil : w.dropFirst(3).joined(separator: " ")
            faceSeen = nil
            if watching && times[Store.dayKey()] == nil {  // this day now counts toward "usual"
                times[Store.dayKey()] = [:]
                UserDefaults.standard.set(times, forKey: "soundTimes")
            }
        case "face" where w.count >= 3:
            faceSeen = Int(w[2])
        case "cue" where w.count >= 4:
            guard let h = Habit(rawValue: w[2]) else { return }
            switch w[3] {
            case "on": CueController.shared.on(h)
            case "hold", "run": CueController.shared.line(h, running: w[3] == "run")
            default: CueController.shared.off(h)
            }
        case "sound" where w.count >= 3:
            if w.count < 4 || w[3] == "first" { count(w[2]) }  // Or 12-18: the repeats of one run are not counted again
            if let h = Habit(rawValue: w[2]) { CueController.shared.sound(h) }
        default:
            NSLog("nail-guard: unknown line from the guard: \(line)")
        }
    }
}
