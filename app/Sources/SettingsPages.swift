// Settings pages of the App and Help groups (Or 12-20: "add support, whats new, about, menubar in the side bar ...
// reorganize it properly"; the icons drawn so you can see them, after Vorssaint's Settings, not copied).
import SwiftUI

extension SettingsView {
    var appearance: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Appearance")
            Card(look: look) {
                HStack(spacing: 12) {
                    ForEach(Accent.themes, id: \.0) { mode, name in
                        let chosen = (store.settings.theme ?? "system") == mode
                        Button { store.settings.theme = mode == "system" ? nil : mode } label: {
                            VStack(spacing: 6) {
                                ThemePicture(mode: mode, chosen: chosen)
                                Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(chosen ? Color.angel : Color.primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(name).accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                Divided()
                row("paintpalette", "Color") {
                    Swatches(value: Binding(get: { Accent(rawValue: store.settings.accent ?? "") ?? .violet },
                                            set: { store.settings.accent = $0 == .violet ? nil : $0.rawValue }),
                             options: Accent.swatches)
                }
            }
        }
    }

    var menuBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Menu bar")
            Card(look: look) {  // Or 12-20: each habit opens in place, "a dropdown, not another screen"; the menu's copy stands beside
                ForEach(Habit.allCases) { h in
                    let on = store.switchOn(h), open = openHabit == h
                    HStack(spacing: 12) {
                        Image(systemName: h.symbol).font(.system(size: 15)).foregroundStyle(Color.angel).frame(width: 22, height: 22)
                        Text(h.name).font(.system(size: 14, weight: .medium))
                        if on { Circle().fill(SettingsView.green).frame(width: 6, height: 6).accessibilityLabel("watched") }
                        Spacer(minLength: 8)
                        // Or 12-21: the row's switch is the menu's own (watching); a posture not saved yet opens its save instead
                        Toggle("", isOn: Binding(get: { on }, set: { v in
                            if v && h == .posture && !store.postureSaved { withAnimation(.snappy(duration: 0.25)) { openHabit = h }; return }
                            if v && !store.inMenu(h) { store.setInMenu(h, true) } else { store.set(h, v) }
                        }))
                            .toggleStyle(MenuSwitch()).labelsHidden().accessibilityLabel("Watching \(h.name)")
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.grey)
                            .rotationEffect(.degrees(open ? 90 : 0))
                    }
                    .frame(minHeight: 48).padding(.horizontal, 8)
                    .background(open ? Color.angel.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.horizontal, -8).contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy(duration: 0.25)) { openHabit = open ? nil : h } }
                    .accessibilityAddTraits(.isButton).accessibilityValue(open ? "open" : "closed")
                    if open { habitBody(h).transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.08)), removal: .opacity.animation(.easeIn(duration: 0.1)))) }  // Or 12-21: sliding from the top crossed the rows above
                    Divided()
                }
                row("chart.bar", "Today against your usual") {
                    Toggle("", isOn: $store.showUsual).toggleStyle(MenuSwitch()).labelsHidden()
                        .accessibilityLabel("Today against your usual in the menu")
                }
            }
            .padding(.bottom, 18)
            Card(look: look, title: "Menu bar icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(56), spacing: 10), count: 5), spacing: 10) {
                    ForEach(Mark.Style.allCases) { m in
                        let chosen = store.menuMark == m
                        Button { withAnimation(.snappy(duration: 0.2)) { store.menuMark = m } } label: {
                            Image(nsImage: Wings.image(m)).renderingMode(.template).resizable().scaledToFit()
                                .frame(width: 32, height: 26)
                                .foregroundStyle(chosen ? Color.angel : Color.primary)
                                .frame(width: 56, height: 46)
                                .background(RoundedRectangle(cornerRadius: 9).fill(chosen ? Color.angel.opacity(0.14) : Color.primary.opacity(0.06)))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(chosen ? Color.angel : Color.clear, lineWidth: 2))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(m.name).accessibilityLabel(m.name).accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                Divided()
                row("pause.circle", "While paused") {  // Or 12-20: "an indicator that people could choose"
                    Picker("", selection: Binding(get: { store.pauseMark }, set: { v in
                        store.pauseMark = v
                        withAnimation { sketchPaused = true }  // the copy above shows it paused for a moment
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withAnimation { sketchPaused = false } }
                    })) {
                        Text("Faded icon").tag("faded")
                        Text("Faded icon and time left").tag("time")
                        Text("Pause sign").tag("sign")
                    }
                    .labelsHidden().fixedSize()
                }
            }
            .padding(.bottom, 18)
        }
    }

    /// The menu's copy, standing beside the list: it never scrolls away, and the list keeps the whole height (Or 12-21).
    var menuBarSide: some View {
        MenuSketch(look: look, open: $openHabit, showPaused: sketchPaused)
            .padding(.top, 62).padding(.trailing, 20).fixedSize()
    }

    var shortcuts: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Keyboard shortcuts")
            Card(look: look) {
                // Or 12-20 "what does the keyboard shortcuts do? its not clear": each name says what the press does
                let names = ["Pause or resume watching", "Save how you sit now", "Mark the last sound as wrong", "Mark a bite it missed"]
                let symbols = ["pause.circle", "figure.stand", "xmark.circle", "plus.circle"]
                let tips = ["Works from any app, without opening the menu.",
                            "Sit straight, then press: Posture compares against this.",
                            "Saves the last 20 seconds, so the next version stops making that sound.",
                            "Saves the last 60 seconds, so the next version catches it."]
                ForEach(Array(zip(Key.actions, names).enumerated()).filter { Store.marking || $0.offset < 2 }, id: \.offset) { i, pair in
                    if i > 0 { Divided() }
                    row(symbols[i], pair.1) {
                        if store.taken.contains(pair.0) {
                            Text("Taken by another app").font(.system(size: 12)).foregroundStyle(.orange)
                        }
                        KeyRecorder(action: pair.0)
                        if store.key(pair.0) != Key.defaults[pair.0]! {  // design pass 12-20: a reset only where there is something to reset
                            Button { store.setKey(pair.0, Key.defaults[pair.0]!) } label: { Image(systemName: "arrow.counterclockwise") }
                                .buttonStyle(.plain).foregroundStyle(look.grey)
                                .help("Back to \(Key.defaults[pair.0]!.label)")
                                .accessibilityLabel("Reset to \(Key.defaults[pair.0]!.label)")
                        }
                    }
                    .help(tips[i])
                }
            }
        }
    }

    var whatsNew: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("What’s New")
            ForEach(News.days, id: \.0) { day, lines in
                Card(look: look, title: day) {
                    ForEach(lines.indices, id: \.self) { i in
                        if i > 0 { Divided() }
                        row("sparkle", lines[i]) { EmptyView() }
                    }
                }
                .padding(.bottom, 18)
            }
        }
    }

    var support: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Support")
            Card(look: look) {
                row("doc.text.magnifyingglass", "The log") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/nail-guard.log")])
                    }
                    .buttonStyle(.angel)
                }
                Divided()
                row("doc.on.clipboard", "Details for a problem report") { CopyDetails() }
            }
            .padding(.bottom, 18)
            Card(look: look, title: "Contact") {
                row("envelope", "Write to us", Links.email) {
                    Button("Email") { NSWorkspace.shared.open(Links.mail) }.buttonStyle(.angel)
                }
                Divided()
                row("ladybug", "Report a problem in public", "On GitHub, where others can follow the fix") {
                    Button("Open") { NSWorkspace.shared.open(Links.newIssue) }.buttonStyle(.angel)
                }
            }
            .padding(.bottom, 18)
            Card(look: look) {
                row("heart", "Help it keep growing", "Free, with no ads and no tracking") {
                    Button("Support") { showCoffee = true }.buttonStyle(.angel)
                }
            }
            .padding(.bottom, 18)
            .sheet(isPresented: $showCoffee) { CoffeeSheet(look: look) }
            Card(look: look, title: "Questions") {  // Or 12-20: the answers in place, each opens under its question
                ForEach(Array(Questions.all.enumerated()), id: \.offset) { i, qa in
                    if i > 0 { Divided() }
                    let open = openQuestion == i
                    HStack(spacing: 12) {
                        Image(systemName: "questionmark.circle").font(.system(size: 15)).foregroundStyle(Color.angel).frame(width: 22, height: 22)
                        Text(qa.0).font(.system(size: 14, weight: .medium))
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(look.grey)
                            .rotationEffect(.degrees(open ? 90 : 0))
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy(duration: 0.25)) { openQuestion = open ? nil : i } }
                    .accessibilityAddTraits(.isButton).accessibilityValue(open ? "open" : "closed")
                    if open {
                        Text(qa.1).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 34).padding(.bottom, 12).transition(.opacity)
                    }
                }
            }
        }
    }

    var about: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Mitto").font(.system(size: 20, weight: .bold))
            Text("Version \(SettingsView.version)").foregroundStyle(look.grey)
            HStack(spacing: 16) {
                Link("Source code", destination: Links.repo)
                Link("Privacy", destination: Links.doc("PRIVACY.md"))
                Link("Terms", destination: Links.doc("TERMS.md"))
                Link("License", destination: Links.doc("LICENSE"))
            }
            .font(.system(size: 12)).foregroundStyle(Color.angel).padding(.top, 8)
            Text("Free and open source under the GNU GPL, version 3.").font(.system(size: 11)).foregroundStyle(look.grey)
        }
        .frame(maxWidth: .infinity).padding(.top, 40)
    }

    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }
}

/// Where the app points people (publish 12-21). The email and the coffee page are Or's; the docs live in the repo.
enum Links {
    static let email = "info@heymitto.com"
    static let coffee = URL(string: "https://buymeacoffee.com/heymitto")!
    static let repo = URL(string: "https://github.com/heymitto/mitto")!
    static let newIssue = URL(string: repo.absoluteString + "/issues/new/choose")!
    static func doc(_ name: String) -> URL { URL(string: repo.absoluteString + "/blob/main/" + name)! }
    /// A mail with the version and macOS already in it, so the first reply need not ask.
    static var mail: URL {
        let body = "\n\n\n—\nMitto \(SettingsView.version)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        var c = URLComponents(); c.scheme = "mailto"; c.path = email
        c.queryItems = [.init(name: "subject", value: "Mitto"), .init(name: "body", value: body)]
        return c.url!
    }
}

/// "Help it keep growing" (Or 12-21 "add the coffee screen", after Vorssaint's): free, nothing leaves the Mac, a
/// coffee if it helps, a star helps others find it. Asked for only from Support: never pops up on its own.
struct CoffeeSheet: View {
    let look: Look
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                Text("Help Mitto keep growing").font(.system(size: 20, weight: .bold))
            }
            Text("Mitto is free. The camera picture never leaves your Mac, and there are no ads, no account and no tracking. If it helps you, a coffee helps pay for the next version.")
                .font(.system(size: 14)).foregroundStyle(look.grey).fixedSize(horizontal: false, vertical: true)
            Button { NSWorkspace.shared.open(Links.coffee) } label: {
                Label("Support on Buy Me a Coffee", systemImage: "cup.and.saucer.fill")
            }
            .buttonStyle(.angelProminent)
            Button { NSWorkspace.shared.open(Links.repo) } label: {
                Label("A star on GitHub helps more people find it.", systemImage: "star")
            }
            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(look.grey)
            Text("Everyone gets the same app, whether they give or not.").font(.system(size: 12)).foregroundStyle(look.grey)
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(28).frame(width: 520)
    }
}

/// Copies the version, the macOS version and settings.json, for a message about a problem. "Copied" for 2 s.
private struct CopyDetails: View {
    @EnvironmentObject var store: Store
    @State private var copied = false
    var body: some View {
        Button(copied ? "Copied" : "Copy") {
            let json = (try? String(data: JSONEncoder().encode(store.settings), encoding: .utf8)) ?? ""
            let text = "Mitto \(SettingsView.version)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n\(json)"
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task { try? await Task.sleep(for: .seconds(2)); copied = false }
        }
        .buttonStyle(.angel)
    }
}


/// The menu as a small copy under its icon (Or 12-20, after Vorssaint's: "much smaller and interactive"; then "why
/// we dont see the menubar properly with text? why does it move": the real words, and it stays put above the page).
/// It follows every choice: the icon, the pause look, the habits in the menu and their switches; a habit in it opens
/// that habit below. `showPaused` draws it paused, for the pause look.
struct MenuSketch: View {
    @EnvironmentObject var store: Store
    let look: Look
    @Binding var open: Habit?
    var showPaused = false
    static let width: CGFloat = 260

    var body: some View {
        let paused = store.paused || showPaused
        let sign = paused && store.pauseMark == "sign"
        VStack(alignment: .trailing, spacing: 0) {
            HStack(spacing: 10) {  // the menu bar
                Spacer()
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                HStack(spacing: 3) {
                    Image(nsImage: Wings.image(store.menuMark, paused: paused, sign: sign)).renderingMode(.template).resizable().scaledToFit()
                        .frame(width: 18, height: 14)
                    if paused && store.pauseMark == "time" { Text(store.pauseLeft ?? "14m").monospacedDigit() }
                }
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(Color.primary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                Text("Sun 18:00")
            }
            .font(.system(size: 11)).padding(.horizontal, 8).frame(width: MenuSketch.width, height: 24)
            .background(look.page, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {  // the menu, its words at about 3/4 size
                Text(paused ? "Paused" : store.todayLine().title).font(.system(size: 12, weight: .semibold))
                HStack(spacing: 4) {
                    Circle().fill(paused ? look.grey : SettingsView.green).frame(width: 5, height: 5)
                    Text(paused ? (store.pausedUntil == nil && store.paused ? "until you resume" : "\(store.pauseLeft ?? "14m") left") : "watching")
                }
                .font(.system(size: 9)).foregroundStyle(look.grey).padding(.top, 2).padding(.bottom, 8)
                VStack(spacing: 0) {
                    ForEach(Habit.allCases.filter { store.inMenu($0) }) { h in
                        let lit = open == h
                        HStack(spacing: 6) {
                            Image(systemName: h.symbol).frame(width: 12).foregroundStyle(lit ? Color.angel : Color.primary)
                            Text(h.name)
                            Spacer()
                            if store.showUsual { Capsule().fill(look.grey.opacity(0.4)).frame(width: 22, height: 3) }
                            Capsule().fill(store.switchOn(h) ? Color.angel : look.grey.opacity(0.4)).frame(width: 18, height: 10)
                                .overlay(alignment: store.switchOn(h) ? .trailing : .leading) { Circle().fill(.white).frame(width: 8).padding(1) }
                        }
                        .font(.system(size: 10)).padding(.horizontal, 6).frame(height: 22)
                        .background(lit ? Color.angel.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { open = lit ? nil : h } }
                        .help("Open \(h.name) below").accessibilityLabel(h.name).accessibilityAddTraits(.isButton)
                    }
                }
                .padding(3)
                .background(look.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Pause").font(.system(size: 9, weight: .semibold)).foregroundStyle(look.grey).padding(.top, 8).padding(.bottom, 4)
                HStack(spacing: 4) {
                    ForEach(paused ? ["Resume", "⋯"] : ["15 min", "1 hour", "Tomorrow", "⋯"], id: \.self) { t in
                        Text(t).frame(maxWidth: t == "⋯" ? 24 : .infinity).frame(height: 18)
                            .background(look.chip, in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .font(.system(size: 9))
                HStack(spacing: 4) {
                    ForEach([("gearshape", "Settings"), ("power", "Quit")], id: \.0) { s, t in
                        Label(t, systemImage: s).frame(maxWidth: .infinity).frame(height: 18).background(look.chip, in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .font(.system(size: 9)).padding(.top, 8)
            }
            .padding(10).frame(width: MenuSketch.width - 24)
            .background(look.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(look.hair, lineWidth: 0.5))
            .padding(.top, 5).padding(.trailing, 12)
        }
        .animation(.snappy(duration: 0.25), value: store.settings)
        .animation(.snappy(duration: 0.25), value: store.menuMark)
        .animation(.snappy(duration: 0.25), value: "\(store.pauseMark)\(paused)")
    }
}
