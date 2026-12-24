// Settings: one page per habit, then Cue and General (settings board, Or 12-16 "go with your picks on all the
// cards"). Every change is written to settings.json; the guard reads it within a second.
import SwiftUI
import UniformTypeIdentifiers

enum Page: String, CaseIterable, Identifiable {
    case fingers = "Mouth", nose = "Nose", face = "Face", phone = "Phone", posture = "Posture", cue = "Cue",
         general = "General", appearance = "Appearance", menuBar = "Menu bar", shortcuts = "Keyboard shortcuts",
         whatsNew = "What’s New", support = "Support", about = "About"
    var id: String { rawValue }
    var habit: Habit? { Habit.allCases.first { $0.name == rawValue } }  // by its shown name: Mouth is "fingers"
    static let habits: [Page] = [.fingers, .nose, .face, .phone, .posture]
    /// Sidebar groups (Or 12-20 "reorganize it properly"; the habits live on Menu bar): as Vorssaint sorts its own.
    static let essentials: [Page] = [.general, .menuBar, .cue], app: [Page] = [.appearance, .shortcuts], help: [Page] = [.whatsNew, .support, .about]
    var symbol: String {
        if let h = habit { return h.symbol }
        switch self {
        case .cue: return "bell"
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .menuBar: return "menubar.rectangle"
        case .shortcuts: return "command"
        case .whatsNew: return "sparkles"
        case .support: return "lifepreserver"
        default: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var connect = Connect.shared
    @State var page: Page? = .general
    @State private var confirmReset = false
    @Environment(\.colorScheme) var scheme
    var look: Look { Look(dark: scheme == .dark) }
    static let green = Color(red: 0x30 / 255.0, green: 0xd1 / 255.0, blue: 0x58 / 255.0)

    var body: some View {
        NavigationSplitView {
            List {
                Section("Essentials") { ForEach(Page.essentials) { side($0) } }
                Section("App") { ForEach(Page.app) { side($0) } }
                Section("Help") { ForEach(Page.help) { side($0) } }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 320)  // Or 12-21: the sidebar can be dragged a bit
        } detail: {
            HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch page ?? .general {
                    case .cue: cue
                    case .general: general
                    case .appearance: appearance
                    case .menuBar: menuBar
                    case .shortcuts: shortcuts
                    case .whatsNew: whatsNew
                    case .support: support
                    case .about: about
                    default: menuBar  // a habit opens in place on Menu bar (Or 12-20 "a dropdown, not another screen")
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("\(page?.rawValue ?? "")\(store.settings.accent ?? "")")  // a new colour redraws every control on the page
                .transition(.opacity)
            }
            if (page ?? .general) == .menuBar { menuBarSide }  // Or 12-21: the copy beside the list, so the list gets the whole height
            }
            .frame(minWidth: 780)  // narrower clips the pages (12-21: the sidebar was cut off)
            .background(look.page)  // Or 12-18: the boxes stand off a page that is a shade darker
        }
        .frame(minWidth: 1000, idealWidth: 1000, minHeight: 560, idealHeight: AppDelegate.preview == nil ? 640 : 1500)  // preview: tall, so one capture shows the whole page
        .font(.system(size: 13))
        .onAppear { if let p = store.openPage { go(p); store.openPage = nil } else if let h = page?.habit { go(Page(rawValue: h.name)!) } }
        .onChange(of: store.openPage) { _, p in if let p { go(p); store.openPage = nil } }
    }

    /// A habit's page is its dropdown on Menu bar, opened.
    func go(_ p: Page) {
        if let h = p.habit { page = .menuBar; withAnimation(.snappy(duration: 0.25)) { openHabit = h } } else { page = p }
    }

    /// A sidebar row (Or 12-20 "the icons themselves in color, not the background"): the symbol in the accent; the
    /// chosen row is an accent fill with white, in front or not. A habit row keeps its dot (look board 12-16: green =
    /// watched now, ring = in the menu but off, nothing = not in the menu).
    func side(_ p: Page) -> some View {
        let chosen = (page ?? .general) == p
        let on = p.habit.map { store.switchOn($0) } ?? false, inMenu = p.habit.map { store.inMenu($0) } ?? false
        return Button { withAnimation(.easeOut(duration: 0.15)) { page = p } } label: {  // pages cross-fade, never jump
            HStack(spacing: 8) {
                Image(systemName: p.symbol).font(.system(size: 14)).foregroundStyle(chosen ? Color.white : Color.angel).frame(width: 22)
                Text(p.rawValue).font(.system(size: 14)).foregroundStyle(chosen ? Color.white : Color.primary).lineLimit(1)
                Spacer(minLength: 4)
                if on { Circle().fill(SettingsView.green).frame(width: 6, height: 6) }
                else if inMenu { Circle().strokeBorder(chosen ? Color.white : Color.gray, lineWidth: 1).frame(width: 7, height: 7) }
            }
            .padding(.horizontal, 9).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 6).fill(chosen ? Color.square : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.habit == nil ? p.rawValue : "\(p.rawValue), \(on ? "watched" : inMenu ? "in the menu, off" : "not in the menu")")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    func header(_ title: String) -> some View {
        Text(title).font(.system(size: 22, weight: .bold))
            .padding(.bottom, 16)
    }

    /// One setting: its icon (Or 12-16 "add icons to each title/line"), name, the line under it, the control.
    func row<R: View>(_ icon: String?, _ name: String, _ sub: String? = nil, @ViewBuilder right: () -> R) -> some View {
        HStack(spacing: 12) {
            if let icon { Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Color.angel).frame(width: 20, height: 20) }  // Or 12-20: icons in colour; 12-24 "smaller"
            VStack(alignment: .leading, spacing: 1) {  // the line under each setting, as Vorssaint and Raycast do
                Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1).fixedSize()  // DESIGN.md §8: a title never wraps
                if let sub { Text(sub).font(.system(size: 11)).foregroundStyle(look.grey).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.vertical, sub == nil ? 0 : 6)
            Spacer(minLength: 8)
            right()
        }
        .frame(minHeight: 48)
    }

    func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(look.grey)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .padding(.vertical, 8)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: a habit's page: its switch, when it catches you, what counts

    var linked: Bool { store.phoneHeard != nil || connect.paired }
    @State var openHabit: Habit? = AppDelegate.preview != nil ? .fingers : nil
    @State var sketchPaused = false
    @State var openQuestion: Int?  // the preview captures one open
    @State var showCoffee = false

    /// A habit's dropdown on Menu bar: watching and Try it, how it catches you, the timing drawn, what counts.
    @ViewBuilder func habitBody(_ h: Habit) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            let needsPosture = h == .posture && !store.postureSaved
            row("eye", "Watching") {  // the same on/off as the menu's switch; the row above shows it in the menu (Or 12-21)
                if h != .phone || linked {  // audit 16: Try it sits beside what it tries
                    Button("Try it") { CueController.shared.tryIt(h, sound: store.settings.sounds[h.rawValue] ?? "") }
                        .buttonStyle(.angel)
                        .help("Shows this habit’s cue and plays its sound.")
                }
                Toggle("", isOn: Binding(get: { store.switchOn(h) },
                                         set: { on in on && !store.inMenu(h) ? store.setInMenu(h, true) : store.set(h, on) }))
                    .toggleStyle(MenuSwitch()).labelsHidden()
                    .disabled(needsPosture)
                    .help(needsPosture ? "Save your posture first, below." : "")
                    .accessibilityLabel("Watching \(h.name)")
            }
            if h == .phone { ConnectCard(look: look).padding(.vertical, 8) }
            if h != .phone || linked {
                Divided()
                catches(h)
                if h == .posture {
                    Divided()
                    // devil 12-20: a save needs the camera on and you still; a saved posture stops fitting when the camera or screen moves
                    let why = store.postureMissed ? "Didn’t see you sitting still. Try again."
                        : store.postureStale == "camera" ? "The camera changed. Sit straight, then save again."
                        : store.postureStale == "moved" ? "Slouched for 5 minutes: the screen or chair may have moved. Sit straight, then save again."
                        : store.postureSaved ? nil : "Sit straight, then save."
                    row("figure.stand", "Your posture", why) {
                        Button(store.calibrating ? "Hold still…" : "Save posture") { HotKeys.create("calibrate") }
                            .buttonStyle(AngelButton(prominent: !store.postureSaved))
                            .disabled(store.calibrating || store.paused)
                            .help(store.paused ? "Resume first: the camera is off while paused." : "")
                    }
                }
                let t = timingSteps(h)
                Divided()
                TimingPicture(start: t.start, steps: t.steps, look: look).padding(.vertical, 10)
                timing(h)
                counts(h)
            } else {
                Text("Link your iPhone first. The rest shows once it is linked.")
                    .font(.system(size: 12)).foregroundStyle(look.grey).padding(.vertical, 8)
            }
            if h == .phone && linked { phoneModes.padding(.top, 12) }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .background(look.page, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.bottom, 10)
    }

    /// The timing picture's steps, from the same values as the rows under it.
    /// shortcut: the repeats (1 s, posture 30 s) are the guard's defaults (--repeat, posture tracker); change both together.
    /// Audit 6 (Or 12-19, option 1): each time on the line is itself the choice, so no row repeats it.
    func timingSteps(_ h: Habit) -> (start: String, steps: [TimingPicture.Step]) {
        let s = { (v: Double) in String(format: "%g s", v) }
        let start = [Habit.fingers: "Touch", .nose: "Touch", .face: "Touch", .posture: "Slouch", .phone: "Phone in use"][h]!
        let key: WritableKeyPath<PerHabit, Double?> = h == .phone ? \.hands_off : \.hold
        let options: [Double] = h == .phone ? [1, 2, 5] : h == .posture ? [5, 10, 30] : h == .face ? [1, 2, 5] : [0.5, 1, 2]
        let now = store.settings.per?[h.rawValue]?[keyPath: key] ?? (h == .phone ? 1 : h == .posture ? 10 : h == .face ? 2 : 0.5)
        let firstChoice = TimingPicture.Choice(options: options.map { ($0, s($0)) }, value: now,
                                               set: { v in store.setPer(h) { $0[keyPath: key] = v } })
        let first = h == .phone ? "hands off \(s(now))" : s(now)
        let waits: [Double] = (h == .phone ? [0] : []) + [1, 3, 5]
        let waitChoice = TimingPicture.Choice(options: waits.map { ($0, $0 == 0 ? "at once" : s($0)) }, value: store.wait(h),
                                              set: { v in store.setPer(h) { $0.wait = v } })
        let mix = store.mix(h)
        var steps: [TimingPicture.Step] = []
        if mix == "sound" {
            steps.append(.init(label: "Sound", after: first, hot: true, choice: firstChoice))
        } else {
            steps.append(.init(label: "Cue shows", after: first, hot: false, choice: firstChoice))
            if mix == "cue_sound" {
                steps.append(.init(label: "Sound", after: store.wait(h) == 0 ? "at once" : s(store.wait(h)), hot: true, choice: waitChoice))
            }
        }
        if mix != "cue" && !store.once(h) { steps.append(.init(label: "Again", after: "every \(s(h == .posture ? 30 : 1))", hot: true)) }
        return (start, steps)
    }

    @ViewBuilder func catches(_ h: Habit) -> some View {
        row("bell", "When it catches you") {
            Picker("", selection: Binding(get: { store.mix(h) }, set: { v in store.setPer(h) { $0.mix = v } })) {
                Text("Cue, then sound").tag("cue_sound")
                Text("Cue only").tag("cue")
                Text("Sound only").tag("sound")
            }
            .labelsHidden().fixedSize()
        }
        Divided()
        if store.mix(h) == "cue" {
            note("No sound with Cue only.")
        } else {
            row("speaker.wave.2", "Sound") {
                Picker("", selection: Binding(get: { store.settings.sounds[h.rawValue] ?? "" },
                                              set: { $0 == "add" ? addSound(h) : (store.settings.sounds[h.rawValue] = $0) })) {
                    ForEach(SettingsView.systemSounds, id: \.self) { p in
                        Text(URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent).tag(p)
                    }
                    let own = Store.ownSounds
                    if !own.isEmpty {
                        Divider()
                        ForEach(own, id: \.self) { p in
                            Text(URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent).tag(p)
                        }
                    }
                    Divider()
                    Text("Add sound…").tag("add")
                }
                .labelsHidden().fixedSize()
                .onAppear { store.dropMissingSounds() }
                Button {
                    Store.play(store.settings.sounds[h.rawValue] ?? "")
                } label: { Image(systemName: "play.fill") }
                .buttonStyle(.angel)
                .accessibilityLabel("Play the \(h.name) sound")
            }
        }
    }

    /// Or 12-16: "an option to add a sound". The file is copied into ~/nail-guard/sounds, so moving the original never
    /// silences the habit, and from there it shows in every habit's list.
    func addSound(_ h: Habit) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = "Choose a sound for \(h.name)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let say = { (text: String) in let a = NSAlert(); a.messageText = text; a.runModal() }
        guard let test = NSSound(contentsOf: url, byReference: true), test.duration > 0 else { return say("This file can’t be played.") }
        let fm = FileManager.default, ext = url.pathExtension, stem = url.deletingPathExtension().lastPathComponent
        var dest = URL(fileURLWithPath: Store.soundsDir + url.lastPathComponent), n = 2
        while fm.fileExists(atPath: dest.path), !fm.contentsEqual(atPath: dest.path, andPath: url.path) {  // same name, other file
            dest = URL(fileURLWithPath: Store.soundsDir + "\(stem) \(n)" + (ext.isEmpty ? "" : ".\(ext)"))
            n += 1
        }
        do {
            try fm.createDirectory(atPath: Store.soundsDir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: dest.path) { try fm.copyItem(at: url, to: dest) }
            store.settings.sounds[h.rawValue] = dest.path
            Store.play(dest.path)
        } catch {
            say("Couldn’t add it: \(error.localizedDescription)")
        }
    }

    /// Inside the fold: when the sound comes and how often.
    @ViewBuilder func timing(_ h: Habit) -> some View {
        if store.mix(h) != "cue" {
            Divided()
            row("repeat", "Repeat") {
                Segments(value: Binding(get: { store.once(h) }, set: { v in store.setPer(h) { $0.once = v } }),
                         options: [(false, "Until I stop"), (true, "Once")])
            }
        }
    }

    /// One "What counts" choice: the guard's steps (STEPS in nail_guard.py), today's value as the default.
    func steps(_ h: Habit, _ icon: String, _ name: String, _ sub: String?, _ key: WritableKeyPath<PerHabit, Double?>,
               _ options: [(Double, String)], _ standard: Double, drawing: AnyView? = nil) -> some View {
        row(icon, name, sub) {
            if let drawing { drawing.padding(.vertical, 6) }
            Segments(value: Binding(get: { store.settings.per?[h.rawValue]?[keyPath: key] ?? standard },
                                    set: { v in store.setPer(h) { $0[keyPath: key] = v } }), options: options)
        }
    }

    /// What counts beyond time: a distance, drawn beside its choice.
    @ViewBuilder func counts(_ h: Habit) -> some View {
        switch h {
        case .nose:
            Divided()
            steps(h, "scope", "How close", nil, \.near,
                  [(0.06, "Touching"), (0.10, "Close"), (0.14, "Near")], 0.10,
                  drawing: AnyView(NoseRings(near: store.settings.per?["nose"]?.near ?? 0.10, look: look)))
        case .posture:
            Divided()
            steps(h, "arrow.down.to.line", "How much slouch", nil, \.drop,
                  [(0.15, "Small"), (0.25, "Medium"), (0.35, "Big")], 0.25,
                  drawing: AnyView(SlouchDrop(drop: store.settings.per?["posture"]?.drop ?? 0.25, look: look)))
        case .fingers, .face, .phone: EmptyView()
        }
    }

    // MARK: Cue: the look, for every habit

    static let systemSounds: [String] = {
        let dir = "/System/Library/Sounds"
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
            .filter { $0.hasSuffix(".aiff") }.sorted().map { "\(dir)/\($0)" }
    }()
    var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }

    /// One cue as a small picture of itself; a tap picks it (up to two, GuardSettings.pick) and shows it once.
    func tile(_ p: String, _ name: String) -> some View {
        let parts = store.settings.parts, on = parts.contains(p)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { store.settings.pick(p, !on) }
            if !on { if p == "gray" { Gray.shared.preview() } else { CueController.shared.peek() } }
        } label: {
            VStack(spacing: 7) {
                CuePicture(parts: [p], color: store.settings.cueColor,
                           gray: store.gray, dim: store.dim, glow: store.settings.safeGlow)
                    .frame(width: 300).scaleEffect(0.5).frame(width: 150, height: 52)
                    .padding(4).overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Color.angel : Color.clear, lineWidth: 2))
                HStack(spacing: 5) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.angel : look.grey)
                    Text(name).font(.system(size: 12, weight: on ? .semibold : .regular))
                }
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on && parts.count == 1 ? "Pick another first: one always shows." : "")
        .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    var cue: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("Cue")
            Card(look: look, title: "When it catches you, show") {  // Or 12-21: picture tiles, up to two
                let all = [("pill", hasNotch ? "Pill" : "Pill from the top"), ("glow", "Notch glow"), ("edges", "Screen glow"), ("gray", "Gray and dim")]
                    .filter { hasNotch || $0.0 != "glow" }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(all, id: \.0) { p, name in tile(p, name) }
                }
                .padding(.vertical, 12)
                HStack {
                    Spacer()
                    Button("Try it") {
                        let h = Habit.allCases.first { store.isOn($0) } ?? .fingers
                        CueController.shared.tryIt(h, sound: store.settings.sounds[h.rawValue] ?? "")
                    }
                    .buttonStyle(AngelButton(prominent: true))
                    Spacer()
                }
                .padding(.bottom, 12)
            }
            .padding(.bottom, 18)
            Card(look: look) {
                let parts = store.settings.parts
                if hasNotch && !Set(parts).isDisjoint(with: ["pill", "glow"]) {  // Or 12-21: only the cues that hug the notch
                    fit("arrow.left.and.right", "Notch fit: width", \.fitW, nil, ("Narrower", "Wider"))
                    Divided()
                    fit("arrow.up.and.down", "Notch fit: height", \.fitH, nil, ("Shorter", "Taller"))
                    Divided()
                }
                if (hasNotch && parts.contains("glow")) || parts.contains("edges") {  // Or 12-20 "how big, small etc they could see the glow"
                    row("light.max", "Glow size") {
                        Text("Smaller").font(.system(size: 11)).foregroundStyle(look.grey)
                        Slider(value: Binding(get: { store.settings.safeGlow },
                                              set: { store.settings.glow = abs($0 - 1) < 0.05 ? nil : ($0 * 10).rounded() / 10; CueController.shared.peek() }),
                               in: 0.5...1.8)
                            .frame(width: 140).labelsHidden().accessibilityLabel("Glow size")
                        Text("Bigger").font(.system(size: 11)).foregroundStyle(look.grey)
                    }
                    Divided()
                }
                if parts.contains("gray") {  // Or 12-21: no separate Gray switch; the slider grays and dims the screen while it moves
                    row("sun.min", "How dark") {
                        Text("Lighter").font(.system(size: 11)).foregroundStyle(look.grey)
                        Slider(value: Binding(get: { store.dim }, set: { store.settings.dim = ($0 * 20).rounded() / 20; Gray.shared.preview() }), in: 0...0.7)
                            .frame(width: 140).labelsHidden()
                            .accessibilityLabel("How dark the screen gets")
                        Text("Darker").font(.system(size: 11)).foregroundStyle(look.grey)
                    }
                    Divided()
                }
                if !store.screenCue {  // Or 12-20: the symbol, line and glow in any colour; it shows on the notch while picked
                    row("paintpalette", "Color") {
                        Swatches(value: Binding(get: { store.settings.cueColor ?? "orange" },
                                                set: { store.settings.cueColor = $0 == "orange" ? nil : $0; CueController.shared.peek() }),
                                 options: CueColor.swatches)
                        ColorPicker("", selection: Binding(get: { CueColor.color(store.settings.cueColor) },
                                                           set: { store.settings.cueColor = CueColor.hex($0); CueController.shared.peek() }),
                                    supportsOpacity: false)  // Or 12-21: any colour
                            .labelsHidden().help("Any colour").accessibilityLabel("Any colour")
                    }
                    Divided()
                }
                row("rectangle.on.rectangle", "Show the cue on") {
                    Picker("", selection: Binding(get: { store.settings.cueScreen ?? "active" }, set: { store.settings.cueScreen = $0; CueController.shared.peek() })) {  // shows where
                        Text("Active screen").tag("active")  // audit 17: the same short words as the iPhone
                        Text("Mouse’s screen").tag("mouse")
                        Text("Main screen").tag("main")
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
    }

    /// One notch-fit slider, -10...10 points; the cue shows while it moves.
    func fit(_ icon: String, _ name: String, _ key: WritableKeyPath<GuardSettings, Double?>, _ sub: String?,
             _ ends: (String, String)) -> some View {
        let v = store.settings[keyPath: key] ?? 0
        return row(icon, name, sub) {
            Text(ends.0).font(.system(size: 11)).foregroundStyle(look.grey)
            Slider(value: Binding(get: { v }, set: { store.settings[keyPath: key] = $0.rounded(); CueController.shared.peek() }),
                   in: -10...10, step: 1)
                .frame(width: 140).labelsHidden()
                .accessibilityLabel(name)
                .accessibilityValue(v == 0 ? "standard" : "\(Int(abs(v))) \(v < 0 ? ends.0.lowercased() : ends.1.lowercased())")
            Text(ends.1).font(.system(size: 11)).foregroundStyle(look.grey)
            Button { store.settings[keyPath: key] = nil; CueController.shared.peek() } label: { Image(systemName: "arrow.counterclockwise") }
                .help("Back to 0").accessibilityLabel("Reset \(name)").disabled(v == 0)
        }
    }

    // MARK: Phone: one question, what should beep (strictness board A, Or 12-16 "go with your picks"). Two answers,
    // each with its own apps under it; "Any unlocked screen" is the second answer with nothing allowed.
    static let modes = [("apps", "Only the apps I choose"), ("strict", "Everything, except apps I allow")]
    var hours: [PhoneHours] { store.settings.phone_hours ?? [] }
    /// "unlocked" (written before 12-16) shows as the second answer: strict with nothing allowed beeps the same.
    static func answer(_ mode: String) -> String { mode == "apps" ? "apps" : "strict" }
    @State private var changeApps = AppDelegate.preview != nil  // open in the preview captures, like the fold
    @AppStorage("pickOnMac") var pickOnMac = false  // AppSource's choice: on the iPhone or here on the Mac

    var phoneModes: some View {
        VStack(alignment: .leading, spacing: 0) {
            Card(look: look, title: "Apps that count") {
                ForEach(Array(SettingsView.modes.enumerated()), id: \.offset) { i, m in
                    let on = SettingsView.answer(store.settings.phone_mode) == m.0
                    if i > 0 { Divided() }
                    Button { store.settings.phone_mode = m.0; changeApps = false } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: on ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 14)).foregroundStyle(on ? Color.angel : look.grey)
                                .padding(.top, 1)
                            Text(m.1).font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    if on { chosenApps(allowed: m.0 == "strict").padding(.leading, 24).padding(.bottom, 18) }
                }
            }
            Spacer().frame(height: 14)
            HStack {
                Label2(text: "Different at certain hours", look: look)
                Spacer()
                Button("Add hours") { store.settings.phone_hours = hours + [PhoneHours()] }.buttonStyle(.angel)
            }
            Card(look: look) {
                ForEach(Array(hours.enumerated()), id: \.offset) { i, w in
                    HStack(spacing: 6) {
                        Picker("", selection: hourBinding(i, \.days)) {
                            Text("Weekdays").tag("weekdays")
                            Text("Weekend").tag("weekend")
                            Text("Every day").tag("every")
                        }
                        .labelsHidden().fixedSize()
                        DatePicker("", selection: timeBinding(i, \.start), displayedComponents: .hourAndMinute).labelsHidden()
                        Text("to")
                        DatePicker("", selection: timeBinding(i, \.end), displayedComponents: .hourAndMinute).labelsHidden()
                        Spacer(minLength: 0)
                        Picker("", selection: Binding(get: { SettingsView.answer(hourBinding(i, \.mode).wrappedValue) },
                                                      set: { hourBinding(i, \.mode).wrappedValue = $0 })) {
                            Text("Chosen apps").tag("apps")  // short names: the row must fit the window
                            Text("Everything, except").tag("strict")
                        }
                        .labelsHidden().fixedSize()
                        Button { var h = hours; h.remove(at: i); store.settings.phone_hours = h.isEmpty ? nil : h } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain).foregroundStyle(look.grey).accessibilityLabel("Remove these hours")
                    }
                    .frame(minHeight: 38)
                    Divided()
                }
            }
        }
    }

    /// Under the chosen answer: its apps with their icons, and the way to change them.
    @ViewBuilder func chosenApps(allowed: Bool) -> some View {
        let ids = (allowed ? store.settings.allowedApps : store.settings.apps) ?? []
        let apps = ids.compactMap { id in (AppList.beep + AppList.allowed).first { $0.id == id } }
        VStack(alignment: .leading, spacing: 8) {
            if !apps.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(apps) { a in
                        HStack(spacing: 6) {
                            AppIcon(app: a, size: 18)
                            Text(a.name).font(.system(size: 12)).lineLimit(1)
                        }
                    }
                }
            } else if allowed && !store.allowedSeen {
                Text("None allowed yet, so every unlocked screen counts.").font(.system(size: 12)).foregroundStyle(.orange)
            } else {  // screen check 12-18 card 2A: the line follows how the apps are chosen
                let what = allowed ? "the allowed apps" : "the apps"
                if !pickOnMac { Text("Pick \(what) in Shortcuts on your iPhone.").font(.system(size: 12)).foregroundStyle(look.grey) }
            }
            if changeApps {
                AppSource(allowed: allowed, look: look)
                Button("Done") { changeApps = false }.buttonStyle(.angel)
            } else {
                Button(allowed ? "Change allowed apps…" : "Change apps…") { changeApps = true }.buttonStyle(.angel)
            }
        }
    }

    func hourBinding(_ i: Int, _ k: WritableKeyPath<PhoneHours, String>) -> Binding<String> {
        Binding(get: { i < hours.count ? hours[i][keyPath: k] : "" },
                set: { var h = hours; guard i < h.count else { return }; h[i][keyPath: k] = $0; store.settings.phone_hours = h })
    }

    /// "HH:MM" in settings.json, a clock in the picker.
    func timeBinding(_ i: Int, _ k: WritableKeyPath<PhoneHours, String>) -> Binding<Date> {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return Binding(get: { f.date(from: i < hours.count ? hours[i][keyPath: k] : "09:00") ?? Date() },
                       set: { hourBinding(i, k).wrappedValue = f.string(from: $0) })
    }

    // MARK: General: open at login, camera, pause on its own, what is kept, the shortcuts, reset
    var general: some View {
        VStack(alignment: .leading, spacing: 0) {
            header("General")
            Card(look: look) {
                row("power", "Open at login") {
                    Toggle("", isOn: Binding(get: { store.openAtLogin }, set: { store.setOpenAtLogin($0) }))
                        .toggleStyle(MenuSwitch()).labelsHidden()
                }
                Divided()
                let names = Store.cameras + (store.cameraMissing.map { [$0] } ?? [])
                row("camera", "Camera", store.cameraMissing.map { "\($0) is not connected. Using the built-in camera." }) {
                    Picker("", selection: Binding(get: { store.settings.camera ?? names.first ?? "" },
                                                  set: { store.settings.camera = $0; store.pickCamera() })) {
                        ForEach(names, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            .padding(.bottom, 18)
            Card(look: look, title: "Stop watching while I use") {  // Or 12-21 "dont understand it": the title says what it does
                ForEach(store.settings.pauseApps ?? [], id: \.self) { id in
                    HStack(spacing: 10) {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
                        }
                        Text(SettingsView.appName(id)).font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 8)
                        Button { store.settings.pauseApps = (store.settings.pauseApps ?? []).filter { $0 != id }; store.checkFront() } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain).foregroundStyle(look.grey).accessibilityLabel("Remove \(SettingsView.appName(id))")
                    }
                    .frame(minHeight: 44)
                    Divided()
                }
                HStack(spacing: 10) {
                    if (store.settings.pauseApps ?? []).isEmpty {
                        Image(systemName: "plus.app").font(.system(size: 13)).foregroundStyle(Color.angel).frame(width: 20, height: 20)
                        Text("Add an app, like Zoom or FaceTime").font(.system(size: 13, weight: .medium))
                    }
                    Spacer(minLength: 8)
                    Button("Add app…") { addPauseApp() }.buttonStyle(.angel)
                }
                .frame(minHeight: 44)
            }
            .padding(.bottom, 18)
            Card(look: look, title: "What is kept") {
                row("lock", "Only on this Mac. No picture is ever saved.") { EmptyView() }  // a row, never a grey paragraph (L-81)
                Divided()
                row("trash", "Delete the log after") {
                    Segments(value: $store.keepLog, options: [(30, "30 days"), (90, "90 days"), (0, "Never")])
                }
            }
            .padding(.bottom, 18)
            HStack {
                Spacer()
                Button("Reset settings…") { confirmReset = true }.buttonStyle(.angel)
            }
            .padding(.top, 16)
            .confirmationDialog("Reset all settings?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) { store.reset() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your counts, marks and saved posture stay.")
            }
        }
    }

    static func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func addPauseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        store.settings.pauseApps = Array(Set((store.settings.pauseApps ?? []) + ids)).sorted()
        store.checkFront()
    }
}

/// Click, then press keys: the first key with Command, Control or Option becomes the shortcut.
struct KeyRecorder: View {
    let action: String
    @EnvironmentObject var store: Store
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? store.key(action).label : "Press keys…") { monitor == nil ? start() : stop() }
            .frame(minWidth: 96)
            .accessibilityLabel("Shortcut \(store.key(action).label). Click to change.")
    }

    private func start() {
        HotKeys.unregister()  // pressing the old keys records them instead of pausing
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stop(); return nil }  // Esc
            let f = e.modifierFlags.intersection([.control, .option, .shift, .command])
            guard !f.intersection([.control, .option, .command]).isEmpty,
                  let ch = e.charactersIgnoringModifiers?.uppercased(), !ch.isEmpty else { NSSound.beep(); return nil }
            var mods = 0, label = ""
            if f.contains(.control) { mods |= 4096; label += "⌃" }
            if f.contains(.option) { mods |= 2048; label += "⌥" }
            if f.contains(.shift) { mods |= 512; label += "⇧" }
            if f.contains(.command) { mods |= 256; label += "⌘" }
            stop()
            store.setKey(action, Key(code: UInt32(e.keyCode), mods: UInt32(mods), label: label + ch))
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        HotKeys.register()
    }
}
