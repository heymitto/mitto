// Starts the guard (run.sh) as this app's child, restarts it 30 s after it stops, and reads its output:
// "@ui" lines go to the Store, the rest to ~/Library/Logs/nail-guard.log as before.
// Moved from hotkey/main.swift (NailGuardKey), with the four Control-Option-Command keys.
import Cocoa
import Carbon

final class GuardRunner {
    static let shared = GuardRunner()
    // One fixed path: nothing read from a file can point the camera permission at other code.
    let runScript = codeFolder + "run.sh"
    let logPath = NSHomeDirectory() + "/Library/Logs/nail-guard.log"
    private var process: Process?
    private var stopping = false
    private var buffer = Data()
    private var lastLines: [String] = []  // the run's last output, for the reason it stopped
    private var heardUI = false  // this run reached the "@ui" lines: it started fine

    /// Card 9 (Or 12-18, "Say the reason"): what stopped the guard, in plain words.
    static func reason(_ lines: [String]) -> String {
        let all = lines.joined(separator: "\n")
        if all.contains("can’t open input file") || all.contains("can't open input file") { return "Its files are missing. Install it again." }
        if all.contains("python") && all.contains("no such file") { return "Its Python setup is missing. Run the install script again." }
        if all.contains("ModuleNotFoundError") || all.contains("ImportError") { return "A part it needs is missing. Run the install script again." }
        if let last = lines.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return "It stopped: " + String(last.trimmingCharacters(in: .whitespaces).prefix(90))
        }
        return "It stopped without saying why."
    }

    private func failed(_ why: String) {
        Store.shared.failedStarts += 1
        Store.shared.failReason = why
    }

    func start() {
        guard !stopping else { return }
        let fm = FileManager.default
        if !fm.fileExists(atPath: logPath) { fm.createFile(atPath: logPath, contents: nil) }
        guard let log = FileHandle(forWritingAtPath: logPath) else {
            NSLog("nail-guard: cannot write \(logPath); guard not started")
            return
        }
        log.seekToEndOfFile()
        let pipe = Pipe()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-f", runScript]  // -f: no shell startup files (run.sh says why)
        p.environment = guardEnvironment()
        p.standardOutput = pipe
        p.standardError = pipe
        buffer = Data()
        lastLines = []
        heardUI = false
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self, !data.isEmpty else { h.readabilityHandler = nil; return }
            self.buffer.append(data)
            while let nl = self.buffer.firstIndex(of: 10) {
                let lineData = self.buffer[self.buffer.startIndex...nl]
                self.buffer.removeSubrange(self.buffer.startIndex...nl)
                let line = String(decoding: lineData.dropLast(), as: UTF8.self)
                if line.hasPrefix("@ui ") {
                    if !self.heardUI { self.heardUI = true; DispatchQueue.main.async { Store.shared.failedStarts = 0 } }
                    DispatchQueue.main.async { Store.shared.handle(line) }
                } else {
                    self.lastLines = Array((self.lastLines + [line]).suffix(5))
                    if line.hasPrefix("iPhone: allowed app") {  // the allowed-apps automation works: Strict is real now
                        DispatchQueue.main.async { Store.shared.allowedSeen = true; Store.shared.phoneHeard = Date() }
                    } else if line.hasPrefix("iPhone: app ") {
                        DispatchQueue.main.async { Store.shared.phoneHeard = Date() }
                    }
                    if Date() >= self.nextLogCheck { self.nextLogCheck = Date().addingTimeInterval(3600); self.trim(log) }
                    log.write(lineData)
                }
            }
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                Store.shared.running = false
                Store.shared.watching = false
                CueController.shared.closeAll()
                guard let self, !self.stopping else { return }
                if !self.heardUI { self.failed(GuardRunner.reason(self.lastLines)) }
                NSLog("nail-guard: guard stopped (status \(proc.terminationStatus)); starting it again in 30 s")
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.start() }
            }
        }
        do {
            try p.run()
            process = p
            Store.shared.running = true
        } catch {
            NSLog("nail-guard: could not start \(runScript): \(error); trying again in 30 s")
            failed("Its files are missing. Install it again.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.start() }
        }
    }

    /// Settings › General › Delete the log after 30 or 90 days: empties it in place (the guard keeps writing to it).
    private var nextLogCheck = Date()
    private func trim(_ log: FileHandle) {
        let d = UserDefaults.standard, days = d.integer(forKey: "keepLog")
        guard days > 0 else { return }
        let born = (try? FileManager.default.attributesOfItem(atPath: logPath)[.creationDate] as? Date) ?? Date()
        let since = d.object(forKey: "logSince") as? Date ?? born
        guard Date().timeIntervalSince(since) > Double(days) * 86400 else { return }
        log.truncateFile(atOffset: 0)
        d.set(Date(), forKey: "logSince")
    }

    /// Ctrl+C first (the guard writes its last bites), then a hard stop after 5 s.
    func stop() {
        stopping = true
        guard let p = process, p.isRunning else { return }
        p.interrupt()
        let deadline = Date().addingTimeInterval(5)
        while p.isRunning && Date() < deadline { usleep(100_000) }
        if p.isRunning { p.terminate() }
    }
}

// MARK: Control-Option-Command keys. Carbon hot keys need no Accessibility permission.
//   N pause or resume · P "I am sitting straight now" · F wrong beep · M it missed (see marks.py)
enum HotKeys {
    private static var refs: [EventHotKeyRef?] = []

    static func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr else { NSLog("nail-guard: unreadable key event: \(status)"); return status }
            DispatchQueue.main.async {
                switch key.id {
                case 1: Store.shared.paused ? Store.shared.resume() : Store.shared.pause(for: nil)
                case 2: HotKeys.create("calibrate")
                case 3: HotKeys.create("mark_wrong")
                case 4: HotKeys.create("mark_missed")
                default: NSLog("nail-guard: unknown key id \(key.id)")
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
        guard installed == noErr else { NSLog("nail-guard: key handler failed: \(installed)"); return }
        register()
    }

    /// (Re)registers the four keys from Settings; any that fail are shown as taken there.
    static func register() {
        unregister()
        var taken: Set<String> = []
        for (i, action) in Key.actions.enumerated() where Store.marking || i < 2 {
            let k = Store.shared.key(action)
            var ref: EventHotKeyRef?
            let ok = RegisterEventHotKey(k.code, k.mods, EventHotKeyID(signature: OSType(0x4E474B59), id: UInt32(i + 1)),
                                         GetApplicationEventTarget(), 0, &ref)
            if ok != noErr { taken.insert(action); NSLog("nail-guard: \(k.label) is taken: \(ok)") }
            refs.append(ref)
        }
        Store.shared.taken = taken
    }

    /// While Settings records a new key, so pressing the old one is recorded, not acted on.
    static func unregister() {
        refs.compactMap { $0 }.forEach { UnregisterEventHotKey($0) }
        refs = []
    }

    static func create(_ name: String) {
        if !FileManager.default.createFile(atPath: folder + name, contents: nil) {
            NSLog("nail-guard: could not create \(folder + name)")
        }
    }
}
