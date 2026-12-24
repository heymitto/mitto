// Connect iPhone (board 4A), inside Settings › Phone. Two ways to choose the apps (Or 12-15, "both options"):
// on the iPhone (scan the shared shortcuts, which come with no app ticked) or here on the Mac (tick apps, the Mac
// makes the pair with them and sends it by AirDrop). Plus the Bluetooth lock check (ble_pair.py).
import CloudKit
import SwiftUI
import CoreImage.CIFilterBuiltins

/// An iPhone app's own icon (app/Icons, fetched once by tools/app_icons.py), in the iOS rounded square; its first
/// letter when there is none. Or 12-16: "add the icons to apps", as ScreenZen and AppBlock show them.
struct AppIcon: View {
    let app: PhoneApp
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: app.id, withExtension: "png", subdirectory: "Icons"),
               let img = NSImage(contentsOf: url) {
                Image(nsImage: img).resizable().interpolation(.high)
            } else {
                Rectangle().fill(Color.gray.opacity(0.35))
                    .overlay(Text(app.name.prefix(1)).font(.system(size: size * 0.45, weight: .semibold)))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .accessibilityHidden(true)
    }
}

final class Connect: ObservableObject {
    static let shared = Connect()
    @Published var sendLine: [Bool: String] = [:]  // by "allowed": what the last Send did
    @Published var pairing = false
    @Published var pairLine = ""
    /// Test only: the preview shows a new user's card (no iPhone linked, this Wi-Fi not yet home).
    static let newUser = AppDelegate.preview != nil && ProcessInfo.processInfo.environment["NAILGUARD_NEW_USER"] != nil
    @Published var paired = FileManager.default.fileExists(atPath: folder + "ble_phone") && !Connect.newUser
    let links: [String: String] = {
        guard let d = FileManager.default.contents(atPath: codeFolder + "shortcut_links.json"),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return j
    }()

    func qr(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        guard let img = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: img)
        let ns = NSImage(size: rep.size)
        ns.addRepresentation(rep)
        return ns
    }

    /// Makes the pair with the ticked apps (signed by macOS, ~5 s each) and hands it to AirDrop, or, asked by the
    /// iPhone app, puts both files in iCloud for it (Cloud.made, answering that ask's id).
    func send(allowed: Bool, apps: [PhoneApp], forPhone ask: String? = nil) {
        let states = allowed ? ["allowed_open", "allowed_closed"] : ["open", "closed"]
        let names = allowed ? ["Mitto allowed on", "Mitto allowed off"] : ["Mitto phone on", "Mitto phone off"]
        let dir = folder + "shortcuts/mine/"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        sendLine[allowed] = "Making your shortcuts…"
        DispatchQueue.global().async {
            var urls: [URL] = []
            for (state, name) in zip(states, names) {
                let out = dir + name + ".shortcut"
                let p = Process()
                p.executableURL = URL(fileURLWithPath: python)
                p.currentDirectoryURL = URL(fileURLWithPath: codeFolder)
                p.environment = guardEnvironment()
                p.arguments = pythonFlags + ["iphone.py", "make", state, out] + apps.map { "\($0.id)=\($0.name)" }
                let err = Pipe()
                p.standardError = err
                do { try p.run() } catch {
                    DispatchQueue.main.async { self.sendLine[allowed] = "Could not start: \(error.localizedDescription)" }
                    if let ask { Connect.answer(ask, error: "Your Mac couldn’t make the shortcuts.") }
                    return
                }
                p.waitUntilExit()
                guard p.terminationStatus == 0 else {
                    let why = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                        .split(separator: "\n").last.map(String.init) ?? "signing failed"
                    DispatchQueue.main.async { self.sendLine[allowed] = "Could not make the shortcuts: \(why)" }
                    if let ask { Connect.answer(ask, error: "Your Mac couldn’t make the shortcuts: \(why)") }
                    return
                }
                urls.append(URL(fileURLWithPath: out))
            }
            if let ask { return Connect.answer(ask, files: urls) }
            DispatchQueue.main.async {
                guard let airdrop = NSSharingService(named: .sendViaAirDrop), airdrop.canPerform(withItems: urls) else {
                    NSWorkspace.shared.activateFileViewerSelecting(urls)
                    self.sendLine[allowed] = "AirDrop is off. The two files are in Finder: send them to your iPhone."
                    return
                }
                airdrop.perform(withItems: urls)
                self.sendLine[allowed] = "On your iPhone: tap Add Shortcut on each, then turn it on."
            }
        }
    }

    /// The iPhone app's answer: the two files, or why there are none.
    static func answer(_ ask: String, files: [URL] = [], error: String? = nil) {
        let r = CKRecord(recordType: "Made", recordID: Cloud.made)
        r["id"] = ask
        r["error"] = error
        if files.count == 2 { r["on"] = CKAsset(fileURL: files[0]); r["off"] = CKAsset(fileURL: files[1]) }
        Task {
            do { try await Cloud.save(r) } catch { NSLog("nail-guard: shortcuts for the iPhone not saved: \(error)") }
        }
    }

    /// The Bluetooth lock check: ble_pair.py says "unlock" and "lock" twice and finds the phone that follows.
    func pair() {
        guard !pairing else { return }
        pairing = true
        pairLine = "Hold your iPhone near the Mac."
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.currentDirectoryURL = URL(fileURLWithPath: codeFolder)
        p.environment = guardEnvironment()
        p.arguments = pythonFlags + ["-u", "ble_pair.py"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty, let line = String(decoding: d, as: UTF8.self)
                .split(separator: "\n").last.map(String.init) else { return }
            DispatchQueue.main.async { self?.pairLine = line }
        }
        p.terminationHandler = { [weak self] _ in
            out.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                self?.pairing = false
                self?.paired = FileManager.default.fileExists(atPath: folder + "ble_phone")
            }
        }
        do { try p.run() } catch { pairing = false; pairLine = "Could not start: \(error.localizedDescription)" }
    }

    /// The link answers only on a network marked home (iphone.py). You mark it yourself with "This is my home Wi-Fi"
    /// (audit 12-23, Or "do it all": opening the page used to mark any Wi-Fi, a café's too, as home).
    @Published var homeLine = ""  // why marking failed; empty otherwise
    @Published var isHome: Bool?  // the Wi-Fi this Mac is on now counts as home; nil until checked
    func checkHome() { if !Connect.newUser { runHome("is-home") { [weak self] ok in self?.isHome = ok } } }
    func markHome() {
        runHome("home") { [weak self] _ in
            self?.checkHome()
            self?.homeLine = FileManager.default.fileExists(atPath: folder + "home_networks.json")
                ? "" : "No Wi-Fi found. Join your home Wi-Fi, then press this again."
        }
    }
    private func runHome(_ command: String, then: @escaping (Bool) -> Void) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.currentDirectoryURL = URL(fileURLWithPath: codeFolder)
        p.environment = guardEnvironment()
        p.arguments = pythonFlags + ["iphone.py", command]
        p.terminationHandler = { p in
            let ok = p.terminationStatus == 0
            DispatchQueue.main.async { then(ok) }
        }
        try? p.run()
    }
}

/// One way to choose apps: QR codes for the shared empty shortcuts, or a list to tick here and send.
struct AppSource: View {
    let allowed: Bool
    let look: Look
    @EnvironmentObject var store: Store
    @ObservedObject var c = Connect.shared
    @AppStorage("pickOnMac") var onMac = false

    var list: [PhoneApp] { allowed ? AppList.allowed : AppList.beep }
    var ticked: Set<String> { Set((allowed ? store.settings.allowedApps : store.settings.apps) ?? []) }

    func tick(_ id: String, _ on: Bool) {
        var t = ticked
        if on { t.insert(id) } else { t.remove(id) }
        let ordered = list.map(\.id).filter(t.contains)
        if allowed { store.settings.allowedApps = ordered } else { store.settings.apps = ordered }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Segments(value: $onMac, options: [(false, "On my iPhone"), (true, "Here on the Mac")])
                .accessibilityLabel("Choose apps")
            if onMac { mac } else { phone }
        }
        .padding(.vertical, 10)
    }

    var phone: some View {
        let keys = allowed ? ["allowed_open", "allowed_closed"] : ["open", "closed"]
        let first = allowed ? 3 : 1
        return HStack(alignment: .top, spacing: 14) {
            ForEach(Array(keys.enumerated()), id: \.offset) { i, k in
                VStack(spacing: 4) {
                    if let link = c.links[k], let img = c.qr(link) {
                        Image(nsImage: img).interpolation(.none).resizable().frame(width: 96, height: 96)
                            .padding(6).background(.white).clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        RoundedRectangle(cornerRadius: 8).fill(look.chip).frame(width: 108, height: 108)
                            .overlay(Text("No link yet").font(.system(size: 11)).foregroundStyle(look.grey))
                    }
                    Text("\(first + i)").font(.system(size: 12, weight: .semibold))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Scan code \(first) with your iPhone camera, tap Add Shortcut and turn it on.")
                Text("2. Do the same with code \(first + 1).")
                Text(allowed
                     ? "3. Choose your allowed apps in both new automations: Shortcuts › Automation, the \"allowed on\" one, then \"allowed off\"."
                     : "3. Choose the apps that should beep in both new automations: Shortcuts › Automation, the \"phone on\" one, then \"phone off\".")
            }
            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }

    var mac: some View {
        VStack(alignment: .leading, spacing: 8) {
            // A grid of app icons with a tick on the chosen ones, as ScreenZen and AppBlock pick apps.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 8) {
                ForEach(list) { a in
                    let on = ticked.contains(a.id)
                    Button { tick(a.id, !on) } label: {
                        VStack(spacing: 4) {
                            AppIcon(app: a, size: 36)  // screen check 12-18 card 3A: ticked = blue ring and tick
                                .padding(3)
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(on ? Color.angel : .clear, lineWidth: 2))
                                .overlay(alignment: .topTrailing) {
                                    if on {
                                        Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                                            .symbolRenderingMode(.palette).foregroundStyle(Color.white, Color.angel)
                                            .background(Circle().fill(look.card).padding(1))
                                            .offset(x: 5, y: -5)
                                    }
                                }
                            Text(a.name).font(.system(size: 11, weight: on ? .semibold : .regular)).lineLimit(1)
                                .foregroundStyle(on ? Color.primary : look.grey)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(a.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 10) {
                Button("Send to iPhone") { c.send(allowed: allowed, apps: list.filter { ticked.contains($0.id) }) }
                    .disabled(ticked.isEmpty)
                Text(c.sendLine[allowed] ?? (ticked.isEmpty ? "Tick at least one app." : "Sends two shortcuts by AirDrop."))
                    .font(.system(size: 11)).foregroundStyle(look.grey).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The top of Settings › Phone: is the iPhone heard, how its apps are chosen, and the lock check.
struct ConnectCard: View {
    let look: Look
    @EnvironmentObject var store: Store
    @ObservedObject var c = Connect.shared

    var heard: String {
        guard let d = store.phoneHeard else { return "Not connected yet" }
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "d MMM, HH:mm"
        return "Connected · last heard \(f.string(from: d))"
    }

    @State private var open = false
    var linked: Bool { store.phoneHeard != nil || c.paired }

    /// Look board 12-16: once linked, the setup folds into this one row. The apps are chosen under "What should beep?"
    /// (strictness board A, 12-16); "Connect again" opens the pairing again.
    var body: some View {
        Card(look: look) {
            HStack(spacing: 8) {
                Circle().fill(store.phoneHeard == nil ? look.grey : Color.green).frame(width: 8, height: 8)
                Text(heard).font(.system(size: 13, weight: .medium))
                Spacer()
                if linked && c.paired && packedGuard == nil {
                    Button(open ? "Done" : "Connect again") { open.toggle() }  // screen check 12-18 card 4A
                        .buttonStyle(.angel)
                }
            }
            .frame(minHeight: 44)
            .onAppear { c.checkHome() }
            if !linked || open {
                Divided()
                HStack(spacing: 10) {  // first: the iPhone is heard only on a Wi-Fi marked home
                    Image(systemName: "wifi").font(.system(size: 13)).foregroundStyle(look.grey).frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Home Wi-Fi").font(.system(size: 13, weight: .medium))
                        if !c.homeLine.isEmpty { Text(c.homeLine).font(.system(size: 11)).foregroundStyle(look.grey) }  // status (L-81)
                    }
                    .padding(.vertical, 6)
                    Spacer()
                    if c.isHome == true {
                        Label("Home", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12))
                    } else {
                        Button("This is home") { c.markHome() }.buttonStyle(.angelProminent)
                    }
                }
                .frame(minHeight: 44)
            }
            if !linked {
                Divided()
                AppSource(allowed: false, look: look)
            }
            if packedGuard == nil && (!linked || open || !c.paired) {  // the Bluetooth helper is not in the download yet
                Divided()
                HStack(spacing: 10) {
                    Image(systemName: "lock").font(.system(size: 13)).foregroundStyle(look.grey).frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Lock check").font(.system(size: 13, weight: .medium))
                        if c.pairing { Text(c.pairLine).font(.system(size: 11)).foregroundStyle(Color.angel) }  // status, never a caption (L-81)
                    }
                    .padding(.vertical, 6)
                    Spacer()
                    if c.pairing { ProgressView().controlSize(.small) }
                    else if c.paired {
                        HStack(spacing: 8) {
                            Label("Paired", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12))
                            Button("Pair again") { c.pair() }.buttonStyle(.angel)
                        }
                    } else { Button("Pair") { c.pair() }.buttonStyle(.angelProminent) }
                }
                .frame(minHeight: 44)
            }
        }
    }
}
