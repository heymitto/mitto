// Mitto: menu bar app. Board 2A (menu), 6A + 7A + 3A (Settings), marked 12-13.
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// NAILGUARD_PREVIEW=light|dark: the screens without the guard, the keys or settings.json, to check
    /// them against the board (screens are captured by ops, never shown to anyone).
    static let preview = ProcessInfo.processInfo.environment["NAILGUARD_PREVIEW"]
    private var previewWindows: [NSWindow] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        // The icon from this app's own file: macOS keeps the icon of an older build with the same version (it showed
        // the wings in About after the creature came in, 12-24), and About and Coffee draw this one.
        if let i = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) {
            NSApp.applicationIconImage = i
        }
        Store.shared.applyLook()
        if let mode = AppDelegate.preview {
            NSApp.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
            show("Menu preview", MenuView(), at: NSPoint(x: 80, y: 120))
            for (i, page) in Page.allCases.filter({ $0.habit == nil || $0 == .phone }).enumerated() {  // Phone: its setup card
                show("Settings preview \(page.rawValue)", SettingsView(page: page), at: NSPoint(x: 460 + i * 40, y: 120 + i * 40))
            }
            show("Coffee preview", CoffeeSheet(look: Look(dark: mode == "dark")), at: NSPoint(x: 120, y: 160))
            return  // Or 12-16 "why there are so many screens?": no cue on the notch, windows kept off the screens
        }
        HotKeys.install()
        GuardRunner.shared.start()
        NSApp.registerForRemoteNotifications()
        Task { await Store.shared.subscribe() }
        // launchctl bootout and logout send SIGTERM: stop the guard with Ctrl+C first, then exit.
        signal(SIGTERM, SIG_IGN)
        term.setEventHandler { GuardRunner.shared.stop(); exit(0) }
        term.resume()
    }
    func applicationWillTerminate(_ n: Notification) { GuardRunner.shared.stop() }
    /// iCloud: the phone saved settings or an ask. Read them now instead of at the next 2 s tick (Or 12-19, "more immediate").
    func application(_ app: NSApplication, didReceiveRemoteNotification info: [String: Any]) { Task { await Store.shared.syncPhone() } }
    func application(_ app: NSApplication, didFailToRegisterForRemoteNotificationsWithError e: Error) {
        NSLog("nail-guard: no iCloud nudges, the 2 s check still runs: \(e)")
    }
    private func show<V: View>(_ title: String, _ view: V, at p: NSPoint) {
        let w = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        w.title = title
        w.contentView = NSHostingView(rootView: view.environmentObject(Store.shared).tint(.angel))
        w.setFrameTopLeftPoint(NSPoint(x: p.x, y: (NSScreen.main?.frame.maxY ?? 900) - p.y))
        w.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 1)  // behind the desktop: screencapture -l still reads it
        w.orderFrontRegardless()
        previewWindows.append(w)
    }
    private let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
}

@main
struct NailGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var store = Store.shared

    var body: some Scene {
        MenuBarExtra {
            MenuView().environmentObject(store).tint(.angel).id(store.settings.accent)
        } label: {
            MenuLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)
        Window("Mitto Settings", id: "settings") {
            SettingsView().environmentObject(store).tint(.angel)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(Store.firstRun ? .presented : .suppressed)  // the first launch opens on Fingers
    }
}

/// The menu bar icon; while paused it shows the look chosen in Settings › Menu bar (faded, time left, pause sign).
struct MenuLabel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let sign = store.paused && store.pauseMark == "sign"
        let image = Image(nsImage: Wings.image(store.menuMark, paused: store.paused, sign: sign))
        if store.paused, store.pauseMark == "time", let left = store.pauseLeft {
            HStack(spacing: 3) { image; Text(left).monospacedDigit() }
        } else {
            image
        }
    }
}

// MARK: shared look (board colours)

struct Look {
    let dark: Bool
    var page: Color { dark ? Color(white: 0x23 / 255.0) : Color(white: 0xf6 / 255.0) }
    var card: Color { dark ? Color(white: 0x2f / 255.0) : .white }
    var hair: Color { dark ? .white.opacity(0.08) : .black.opacity(0.1) }
    var grey: Color { dark ? Color(white: 0x8e / 255.0) : Color(white: 0x6e / 255.0) }
    var chip: Color { dark ? Color(white: 0x3a / 255.0) : Color(red: 0xe8 / 255.0, green: 0xe8 / 255.0, blue: 0xed / 255.0) }
}

struct Card<Content: View>: View {
    let look: Look
    var title: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        // Or 12-18: "containers and separation", like Vorssaint: each group in its own soft box, hairlines only inside.
        // Or 12-20, measured on Vorssaint: the group's name inside its box, 15 pt corners, 16 pt sides.
        VStack(alignment: .leading, spacing: 0) {
            if let title { Text(title).font(.system(size: 14, weight: .semibold)).padding(.top, 14).padding(.bottom, 2) }
            content
        }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .background(look.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(look.hair, lineWidth: 0.5))
    }
}

struct Divided: View {
    var body: some View { Rectangle().fill(Color.gray.opacity(0.25)).frame(height: 0.5) }
}

struct Label2: View {
    let text: String
    let look: Look
    var trailing: AnyView? = nil
    var body: some View {
        HStack {
            Text(text).font(.sectionTitle)  // DESIGN.md §8: title case, like the iPhone's headers
            Spacer()
            if let trailing { trailing }
        }
        .foregroundStyle(look.grey)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }
}

struct KeyCap: View {
    let keys: String
    let look: Look
    var body: some View {
        Text(keys).font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(look.chip, in: RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: the menu (look board 12-16, calm: one sentence on top, then the rows; no lines, Or 12-16)

struct MenuView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) var openWindow
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) var scheme
    var look: Look { Look(dark: scheme == .dark) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            stateLine.padding(.bottom, 12)  // Or 12-16: no lines and no day line in the menu
            VStack(spacing: 0) { ForEach(shown) { h in row(h) } }  // Or 12-18: the habits in one box
                .padding(6)
                .background(look.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(look.hair, lineWidth: 0.5))
            if bars {
                HStack(spacing: 6) {  // the bars' key, once
                    Capsule().fill(look.grey).frame(width: 14, height: 6)
                    Text("today")
                    RoundedRectangle(cornerRadius: 1).fill(.primary).frame(width: 2, height: 10).padding(.leading, 8)
                    Text("usual by now")
                }
                .font(.system(size: 11)).foregroundStyle(look.grey).padding(.top, 6).padding(.leading, 6)
                .accessibilityHidden(true)
            }
            Text("Pause").font(.sectionTitle).foregroundStyle(look.grey)  // DESIGN.md §8: title case, never capitals
                .padding(.top, 14).padding(.bottom, 6).padding(.leading, 2)
            HStack(spacing: 6) {  // Or 12-16: "a click is fine", pausing needs no hold. Audit 12-18: they look like buttons now
                if store.paused {  // Or 12-20 "not confusing": paused, the one thing to do is resume; the length moves to ⋯
                    TextButton(title: "Resume", icon: "play.fill", look: look) { store.resume() }
                } else {
                    TextButton(title: "15 min", look: look) { store.pause(for: 15 * 60) }
                    TextButton(title: "1 hour", look: look) { store.pause(for: 3600) }
                    TextButton(title: "Tomorrow", look: look) { store.pauseUntilTomorrow() }
                }
                Menu {  // Or 12-19: more lengths, the same list as the iPhone's; 12-20: and a pause with no end
                    Button("Until I resume") { store.pause(for: nil) }
                    Divider()
                    ForEach(PauseChoice.all, id: \.minutes) { c in Button(c.title) { store.pause(for: Double(c.minutes) * 60) } }
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .frame(width: 36, height: 28).background(look.chip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .accessibilityLabel("More pause lengths")
            }
            Rectangle().fill(look.hair).frame(height: 0.5).padding(.vertical, 12)
            HStack(spacing: 6) {
                TextButton(title: "Settings", icon: "gearshape", look: look) { open(nil) }
                Hold(action: { NSApp.terminate(nil) }, hint: { say("Hold to quit") }) { p in
                    HStack(spacing: 5) {
                        Image(systemName: "power")
                        Text(hint ?? "Quit")
                    }
                    .foregroundStyle(hint == nil ? Color.primary : .orange)
                    .frame(maxWidth: .infinity).frame(height: 28)
                    .background(fill(p, look.chip).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous)))
                }
            }
        }
        .font(.system(size: 13))
        .padding(EdgeInsets(top: 16, leading: 14, bottom: 14, trailing: 14))
        .frame(width: 340)
        .background(look.page)
    }

    var shown: [Habit] { Habit.allCases.filter { store.inMenu($0) } }
    /// Today against your usual: on in Settings › General, and only once 3 watched days exist.
    var bars: Bool { store.showUsual && store.usualByNow() != nil }
    @State private var hint: String?
    @State private var hovered: Habit?

    /// Opens Settings, on a page when given (a habit's name, a camera problem).
    func open(_ page: Page?) {
        store.openPage = page
        openWindow(id: "settings")
        dismiss()  // Or 12-15: the menu closes once Settings is open
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Flow check 12-16: a click that is not a hold says so for 2 s.
    func say(_ text: String) {
        withAnimation(.easeOut(duration: 0.15)) { hint = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if hint == text { withAnimation { hint = nil } } }
    }

    /// A background that fills left to right while it is held.
    func fill(_ p: CGFloat, _ base: Color) -> some View {
        ZStack(alignment: .leading) {
            base
            GeometryReader { g in Color.angel.opacity(0.35).frame(width: g.size.width * p) }
        }
    }

    var stateLine: some View {
        let privacy = { _ = NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!) }
        let (title, sub, dot, tap): (String, String, Color, (() -> Void)?) = {
            if store.paused {
                let until = store.pausedUntil.map { "until \($0.formatted(date: .omitted, time: .shortened))" } ?? "until you resume"
                return ("Paused", until, look.grey, nil)
            }
            if let app = store.autoPausedBy { return ("Paused", "While \(app) is open", look.grey, nil) }
            if store.failedStarts >= 2 {  // card 9 (Or 12-18): say why, a click opens the log
                let log = { _ = NSWorkspace.shared.open(URL(fileURLWithPath: GuardRunner.shared.logPath)) }
                return ("Can’t start watching", "\(store.failReason) Click to open the log.", .orange, log)
            }
            if !store.running { return ("Not running", "Starting again in 30 s", .orange, nil) }
            if !store.watching && store.offReason == "no camera access" {
                return ("No camera access", "Click to open Privacy & Security › Camera", .orange, privacy)
            }
            if store.watching, let n = store.faceSeen, n < 10 {  // flow check 12-16: never "Watching" while blind
                return ("Can’t see your face", "Seen in \(n) of 40 frames. Click to check the camera.", .orange, { open(.general) })
            }
            if store.watching {
                let line = store.todayLine()
                let cam = store.cameraMissing.map { "\($0) not connected" }
                let usual = bars ? store.usualByNow().map { "usually \(Int($0.rounded())) by now" } : nil
                return (line.title, [line.count, usual, "watching", cam].compactMap { $0 }.joined(separator: " · "), SettingsView.green, nil)
            }
            return ("Not watching", store.offReason.map { "Camera off: \($0)" } ?? "Starting the camera", look.grey, nil)
        }()
        let line = HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .semibold))
                HStack(spacing: 6) {
                    Circle().fill(dot).frame(width: 7, height: 7)
                    if store.paused, let u = store.pausedUntil, u > Date() {  // Or 12-19: a timer running down, not the end time
                        (Text(timerInterval: Date.now...u, countsDown: true) + Text(" left")).monospacedDigit()
                            .font(.system(size: 12)).foregroundStyle(look.grey)
                    } else {
                        Text(sub).font(.system(size: 12)).foregroundStyle(look.grey)
                    }
                }
            }
            Spacer(minLength: 0)
            if tap != nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(look.grey).padding(.top, 5) }
        }
        .contentShape(Rectangle())
        return Group {
            if let tap { Button(action: tap) { line }.buttonStyle(.plain) } else { line }
        }
    }

    func row(_ h: Habit) -> some View {
        let needsPosture = h == .posture && !store.postureSaved
        return HStack(spacing: 10) {
            Button { open(Page(rawValue: h.name)) } label: {  // flow check 12-16: the name opens its page
                HStack(spacing: 10) {
                    Image(systemName: h.symbol).font(.system(size: 14)).frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 3) {
                            Text(h.name).font(.system(size: 13, weight: .medium))
                            Text("›").font(.system(size: 13, weight: .medium)).foregroundStyle(look.grey)
                                .opacity(hovered == h ? 1 : 0)
                        }
                        if needsPosture {
                            HStack(spacing: 4) {
                                Text("Sit straight, then press").font(.system(size: 12)).foregroundStyle(look.grey)
                                KeyCap(keys: store.key("posture").label, look: look)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 ? h : (hovered == h ? nil : hovered) }
            .accessibilityHint("Opens its settings")
            if !needsPosture, bars, let u = store.usualByNow(h) { UsualBar(today: store.today(h), usual: u, look: look) }
            if !needsPosture {
                Text("\(store.today(h))").font(.system(size: 14)).foregroundStyle(look.grey).monospacedDigit()
                    .frame(width: 30, alignment: .trailing)
                    .accessibilityLabel("\(store.today(h)) today")
            }
            Toggle("", isOn: Binding(get: { store.switchOn(h) }, set: { store.set(h, $0) }))
                .toggleStyle(MenuSwitch()).labelsHidden()
                .disabled(needsPosture)
                .accessibilityLabel("\(h.name) on")
        }
        .padding(.horizontal, 8).frame(minHeight: 40)
        .background(hovered == h ? look.chip.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// One habit's bar (exact board 12-16, Stephen Few's bullet graph): filled = today, the mark = your usual by now.
struct UsualBar: View {
    let today: Int
    let usual: Double
    let look: Look
    var body: some View {
        let w: CGFloat = 84, scale = max(Double(today), usual, 1) * 1.2  // both always fit, with room past the larger
        ZStack(alignment: .leading) {
            Capsule().fill(look.grey.opacity(0.25)).frame(width: w, height: 6)
            Capsule().fill(look.grey).frame(width: w * CGFloat(Double(today) / scale), height: 6)
            RoundedRectangle(cornerRadius: 1).fill(.primary).frame(width: 2, height: 14).offset(x: w * CGFloat(usual / scale) - 1)
        }
        .frame(width: w, height: 14)
        .accessibilityElement()
        .accessibilityLabel("\(today) today, usually \(Int(usual.rounded())) by now")
    }
}

/// A soft filled button that shares its row equally with the others (Or 12-18, like Vorssaint's Settings and Quit).
struct TextButton: View {
    let title: String
    var icon: String? = nil
    let look: Look
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1)
            }
            .frame(maxWidth: .infinity).frame(height: 28)
            .background(hover ? look.chip.opacity(0.7) : look.chip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The menu window is never the active window, so the system switch draws "on" grey. Drawn here: on blue, off grey (Or 12-13, like Vorssaint).
struct MenuSwitch: ToggleStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        Capsule()
            .fill(configuration.isOn ? Color.angel : Color.gray.opacity(0.45))
            .frame(width: 32, height: 18)
            .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
            }
            .opacity(enabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.15), value: configuration.isOn)
            .contentShape(Capsule())
            .onTapGesture { if enabled { configuration.isOn.toggle() } }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityValue(configuration.isOn ? "on" : "off")
            .accessibilityAction { configuration.isOn.toggle() }
    }
}

/// Quit acts only after a 1 s hold (settings board 12-16, from Vorssaint's quit protection); the label fills meanwhile.
/// Pause needs no hold (Or 12-16).
/// A shorter click calls hint. VoiceOver acts at once: a hold is no protection there, only a barrier.
struct Hold<L: View>: View {
    let action: () -> Void
    let hint: () -> Void
    @ViewBuilder var label: (CGFloat) -> L
    @State private var p: CGFloat = 0
    @State private var done = false

    var body: some View {
        label(p)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1, perform: {
                done = true
                p = 0
                action()
            }, onPressingChanged: { pressing in
                if pressing {
                    done = false
                    withAnimation(.linear(duration: 1)) { p = 1 }
                } else {
                    if !done { hint() }
                    withAnimation(.easeOut(duration: 0.15)) { p = 0 }
                }
            })
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}
