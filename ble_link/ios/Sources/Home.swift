// The iPhone app (Or 12-19: "a real mini app ... clear, intuitive, minimalist and most important - beautiful").
// Two tabs, like Screen Time: Today (what happened) and Settings (the Mac's settings, the same keys as settings.json).
// Settings reach the Mac through iCloud (Shared/Cloud.swift); the Mac reads them within 2 s.
import CloudKit
import SwiftUI


final class PhoneSettings: ObservableObject {
    @Published var s: GuardSettings { didSet { Accent.now = Accent(rawValue: s.accent ?? "") ?? .violet; save() } }
    /// True once the Mac's copy came from iCloud: before that nothing is sent, so the defaults never overwrite the Mac.
    @Published var synced = ProcessInfo.processInfo.arguments.contains("-demo")
    /// The habits the Mac really watches (TodayFile.on; posture waits for its saved posture); nil until the Mac's copy came.
    @Published var macOn: [String]?
    private var adopting = false
    private var pending = false  // a change here not yet in iCloud: reading the Mac's copy now would undo it
    private var base: GuardSettings?  // the iCloud copy last read: the Mac takes only what differs from it
    private var push: Task<Void, Never>?
    init() {
        s = UserDefaults.standard.data(forKey: "settings").flatMap { try? JSONDecoder().decode(GuardSettings.self, from: $0) } ?? GuardSettings()
        if synced { s.apps = ["com.burbn.instagram", "com.zhiliaoapp.musically", "com.atebits.Tweetie2"]; s.habits["posture"] = false }  // test only (-demo)
        let a = ProcessInfo.processInfo.arguments  // test only: "-accent pink"
        if let i = a.firstIndex(of: "-accent"), a.indices.contains(i + 1) { s.accent = a[i + 1] }
        Accent.now = Accent(rawValue: s.accent ?? "") ?? .violet
    }
    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: "settings")
        guard synced, !adopting else { return }
        push?.cancel()
        pending = true
        push = Task { try? await Task.sleep(for: .seconds(0.1)); if !Task.isCancelled { await send() } }
    }
    /// Pending stays true until iCloud has it (and nothing changed meanwhile): a failed send is retried by the next
    /// read, never undone by it.
    private func send() async {
        let copy = s
        do {
            try await Cloud.save(Cloud.settingsRecord(copy, from: "phone", base: base))
            if s == copy { pending = false }
        } catch { History.add("Settings not sent: \(error.localizedDescription)") }
    }
    /// The Mac's copy, read every 2 s while open, on pull to refresh and on coming back.
    @MainActor func load() async {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        if pending { push?.cancel(); await send(); return }
        guard let r = await Cloud.fetch(Cloud.settings), let cloud = Cloud.decode(r) else { return }
        synced = true
        guard !pending else { return }  // a tap during the read wins
        base = cloud
        guard s != cloud else { return }  // the same copy redraws nothing
        adopting = true
        s = cloud
        adopting = false
    }
    /// One ask for the Mac (pause, try, apps); a settings change still waiting goes first, so the Mac reads both in order.
    @discardableResult func ask(_ what: String, habit: String? = nil) async -> String? {
        if pending { push?.cancel(); await send() }
        let id = UUID().uuidString
        let r = CKRecord(recordType: "Ask", recordID: Cloud.ask)
        r["id"] = id
        r["what"] = what
        r["habit"] = habit
        do { try await Cloud.save(r); return id } catch { History.add("Ask not sent: \(error.localizedDescription)"); return nil }
    }

    func per(_ h: Habit) -> PerHabit { s.per?[h.rawValue] ?? PerHabit() }
    func setPer(_ h: Habit, _ change: (inout PerHabit) -> Void) {
        var all = s.per ?? [:], p = all[h.rawValue] ?? PerHabit()
        change(&p)
        all[h.rawValue] = p
        s.per = all
    }
    func binding<T>(_ h: Habit, _ key: WritableKeyPath<PerHabit, T?>, _ standard: T) -> Binding<T> {
        Binding(get: { self.per(h)[keyPath: key] ?? standard }, set: { v in self.setPer(h) { $0[keyPath: key] = v } })
    }
    /// One hours row's field, and its clock ("HH:MM" in settings.json).
    func hours(_ i: Int, _ k: WritableKeyPath<PhoneHours, String>) -> Binding<String> {
        Binding(get: { (self.s.phone_hours ?? []).indices.contains(i) ? self.s.phone_hours![i][keyPath: k] : "" },
                set: { v in var h = self.s.phone_hours ?? []; guard h.indices.contains(i) else { return }; h[i][keyPath: k] = v; self.s.phone_hours = h })
    }
    func time(_ i: Int, _ k: WritableKeyPath<PhoneHours, String>) -> Binding<Date> {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        let b = hours(i, k)
        return Binding(get: { f.date(from: b.wrappedValue) ?? Date() }, set: { b.wrappedValue = f.string(from: $0) })
    }
    func removeHours(_ i: Int) {
        var h = s.phone_hours ?? []
        guard h.indices.contains(i) else { return }
        h.remove(at: i)
        s.phone_hours = h.isEmpty ? nil : h
    }
    static func days(_ d: String) -> String { ["weekdays": "Weekdays", "weekend": "Weekend", "every": "Every day"][d] ?? d }
    static func mode(_ m: String) -> String { m == "apps" ? "Chosen apps" : "Everything, except" }
    /// The Mac's own sounds (/System/Library/Sounds). shortcut: sounds added on the Mac show here once settings sync.
    static let sounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]
        .map { "/System/Library/Sounds/\($0).aiff" }

    /// On here, but the Mac has no straight posture saved yet, so it does not watch.
    func waiting(_ h: Habit) -> Bool { h == .posture && (s.habits[h.rawValue] ?? true) && macOn.map { !$0.contains(h.rawValue) } == true }
    func on(_ h: Habit) -> Binding<Bool> {
        Binding(get: { self.s.habits[h.rawValue] ?? true }, set: { self.s.habits[h.rawValue] = $0 })
    }
}

struct RootView: View {
    @StateObject private var settings = PhoneSettings()
    @State private var tab = ProcessInfo.processInfo.arguments.contains("-settings") || ProcessInfo.processInfo.arguments.contains("-habit") ? 1 : 0  // test only: open on Settings
    var body: some View {
        TabView(selection: $tab) {
            TodayTab().id(settings.s.accent).tabItem { Label("Today", systemImage: "sun.max") }.tag(0)
            SettingsTab().tabItem { Label("Settings", systemImage: "gearshape") }.tag(1)
        }
        .tint(.angel)
        .preferredColorScheme(settings.s.theme == "dark" ? .dark : settings.s.theme == "light" ? .light : nil)
        .environmentObject(settings)
        .task(id: tab) { while tab == 1, !Task.isCancelled { await settings.load(); try? await Task.sleep(for: .seconds(2)) } }  // Settings tab: same 2 s
    }
}

// MARK: Today

struct TodayTab: View {
    @EnvironmentObject var settings: PhoneSettings
    @State private var file: TodayFile?
    @State private var lastOk = UserDefaults.standard.object(forKey: "lastOk") as? Date
    @State private var lastFail = UserDefaults.standard.object(forKey: "lastFail") as? Date
    private let demo = ProcessInfo.processInfo.arguments.contains("-demo")

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summary
                    if let w = week { LabeledContent { Text(w) } label: { iconLabel("calendar", "This week") } }  // a value in its row, never a grey line (L-81)
                }
                Section { pauseRow }
                Section("Habits") {
                    // Or 12-19 picked "Today: switch only": a row is its switch; each habit's choices are in Settings › Habits.
                    ForEach(Habit.allCases.filter { !(settings.s.hidden ?? []).contains($0.rawValue) }) { h in habitRow(h) }
                }
            }
            .navigationTitle("Today")
            .toolbar(choosing ? .hidden : .visible, for: .tabBar)  // the pop-up dims the whole screen
            .toolbar { ToolbarItem(placement: .topBarTrailing) { status } }
            .refreshable { await reload() }
            .onChange(of: file) { settings.macOn = file?.on }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in Task { await reload() } }
        }
        // Or 12-19 "when i disable on the mac the phone app does not update": read the Mac's copy every 2 s while open (Or: "takes about 5s, can we lower it?"),
        // also under an open habit page (this task sits on the stack, so a pushed page keeps it running).
        // shortcut: polling, like the Mac's own; a CloudKit push subscription would make it instant.
        .task { while !Task.isCancelled { await reload(); try? await Task.sleep(for: .seconds(2)) } }
        .overlay {  // Or 12-19 "make it pop in the center, not from down"
            if choosing {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { withAnimation { choosing = false } }
                    PauseSheet(cancel: { withAnimation { choosing = false } }) { m in
                        withAnimation { choosing = false }
                        pauseAsk("pause:\(m)", until: Date().addingTimeInterval(Double(m) * 60))
                    }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
    }

    private var fresh: Bool { file?.day == dayKey() }
    /// Whether the Mac really watches it (posture waits for its saved straight posture); nil before the Mac's copy came.
    private func count(_ h: Habit) -> Int { fresh ? file?.counts[h.rawValue] ?? 0 : 0 }
    private var total: Int { Habit.allCases.reduce(0) { $0 + count($1) } }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(total)").font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                Text(total == 1 ? "catch" : "catches").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            }
            bar
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// Today's sounds as one bar, a step of violet per habit (Screen Time's day bar, in our colours).
    private var bar: some View {
        let parts = Habit.allCases.filter { count($0) > 0 }
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    if total == 0 { Capsule().fill(Color(.tertiarySystemFill)) }
                    ForEach(parts) { h in
                        Rectangle().fill(Color.ramp(h)).frame(width: max(4, (g.size.width - CGFloat(parts.count - 1) * 2) * CGFloat(count(h)) / CGFloat(max(total, 1))))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            if total == 0 { Text("Nothing yet today.").font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private var week: String? {
        guard let week = file?.week else { return nil }
        let n = week.values.reduce(0, +)
        guard let last = file?.lastWeek?.values.reduce(0, +) else { return "\(n)" }
        return "\(n) · " + ["quieter than last week", "same as last week", "busier than last week"][trend(Double(n), Double(last)) + 1]
    }

    private func habitRow(_ h: Habit) -> some View {
        let on = settings.s.habits[h.rawValue] ?? true
        return HStack(spacing: 12) {
            Image(systemName: h.symbol).foregroundStyle(on ? Color.angel : Color.secondary).frame(width: 28)  // Or 12-20: the symbol in colour, no tile
            Text(LocalizedStringKey(h.name))
            Spacer()
            if settings.waiting(h) { Text("Save on Mac first").foregroundStyle(.secondary) }  // why the switch does nothing yet
            else if on {  // audit 11: the bar's colour sits by the count, so the bar needs no legend
                HStack(spacing: 6) {
                    if count(h) > 0 { Circle().fill(Color.ramp(h)).frame(width: 8, height: 8) }
                    Text("\(count(h))").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Toggle(LocalizedStringKey(h.name), isOn: settings.on(h)).labelsHidden().tint(Color.angel)
        }
    }

    /// Top right: is the Mac there. Green when it answered last, orange when it did not. "Connected", as the Mac says it.
    private var status: some View {
        let ok = demo || lastOk.map { o in lastFail.map { o > $0 } ?? true } ?? false
        return HStack(spacing: 6) {
            Circle().fill(ok ? Color.green : lastFail == nil ? Color.secondary : Color.orange).frame(width: 7, height: 7)
            Text(ok ? "Mac connected" : lastFail == nil ? "Mac not linked" : "Mac away")  // audit 12
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @State private var pausedHere: Bool?  // what was just asked, until the Mac's copy says so
    @State private var untilHere: Date?
    @State private var missed = false  // the Mac did not do the last pause or resume
    @State private var choosing = ProcessInfo.processInfo.arguments.contains("-pausesheet")  // test only: opens the pop-up
    private var paused: Bool { pausedHere ?? file?.paused ?? false }
    private var until: Date? { pausedHere == nil ? file?.until : untilHere }
    /// Or 12-19: "in iphone it should open a pop up to ask for how long".
    @ViewBuilder private var pauseRow: some View {
        if paused {
            HStack {
                Text("Paused").font(.body.weight(.semibold))
                if let until, until > Date() {  // Or 12-19: "a timer thats running down, instead of writing the time when it resumes"
                    Text(timerInterval: Date.now...until, countsDown: true).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                }
                Spacer()
                Button("Resume") { pauseAsk("resume") }.buttonStyle(.angelProminent)
            }
        } else {
            Button { withAnimation(.spring(duration: 0.3)) { choosing = true } } label: { Label("Pause watching", systemImage: "pause.fill") }
        }
        if missed { Text("Your Mac didn't get it").foregroundStyle(.red) }
    }
    private func pauseAsk(_ what: String, until: Date? = nil) {
        pausedHere = what != "resume"
        untilHere = until
        Task {
            await settings.ask(what)
            try? await Task.sleep(for: .seconds(6))  // the Mac reads asks every 2 s, then its copy reaches iCloud about 2 s later
            await reload()
            let asked = pausedHere
            pausedHere = nil
            guard !demo, let asked, file?.paused ?? false != asked else { return }
            missed = true
            try? await Task.sleep(for: .seconds(3))
            missed = false
        }
    }

    private func reload() async {
        await settings.load()
        lastOk = UserDefaults.standard.object(forKey: "lastOk") as? Date
        lastFail = UserDefaults.standard.object(forKey: "lastFail") as? Date
        if demo {
            file = TodayFile(day: dayKey(), counts: ["fingers": 4, "nose": 2, "phone": 1, "posture": 0],
                             shown: Habit.allCases.map(\.rawValue), on: ["fingers", "nose", "phone"],
                             week: ["fingers": 21, "nose": 9, "phone": 6], lastWeek: ["fingers": 30, "nose": 12, "phone": 9])
            return
        }
        if let r = try? await CKContainer(identifier: TodayFile.container).privateCloudDatabase.record(for: .init(recordName: "today")),
           let json = r["json"] as? String {
            file = try? JSONDecoder().decode(TodayFile.self, from: Data(json.utf8))
        }
    }
}

// MARK: A habit's page (the Mac's habit page, same choices)

struct HabitPage: View {
    @EnvironmentObject var settings: PhoneSettings
    let h: Habit
    @State private var sent = false

    var body: some View {
        Form {
            Section { hero }
            if settings.on(h).wrappedValue {
                Section("When it catches you") {
                    Picker(selection: settings.binding(h, \.mix, settings.s.mix)) {
                        Text("Cue, then sound").tag("cue_sound")
                        Text("Cue only").tag("cue")
                        Text("Sound only").tag("sound")
                    } label: { iconLabel("bell", "Do") }
                    let mix = settings.per(h).mix ?? settings.s.mix
                    if mix != "cue" {
                        HStack(spacing: 14) {
                            Picker(selection: Binding(get: { settings.s.sounds[h.rawValue] ?? "" }, set: { settings.s.sounds[h.rawValue] = $0 })) {
                                let now = settings.s.sounds[h.rawValue] ?? ""
                                ForEach(PhoneSettings.sounds + (PhoneSettings.sounds.contains(now) || now.isEmpty ? [] : [now]), id: \.self) { p in
                                    Text(URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent).tag(p)
                                }
                            } label: { iconLabel("speaker.wave.2", "Sound") }
                            Button { Task { await settings.ask("play", habit: h.rawValue) } } label: {  // audit 14: it rings on the Mac
                                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Color.angel)
                            }
                            .buttonStyle(.borderless).accessibilityLabel("Play on your Mac")
                        }
                    }
                    if mix == "cue_sound" {
                        choice("hourglass", "Sound after the cue", settings.binding(h, \.wait, settings.s.wait ?? 1),
                               (h == .phone ? [(0.0, "At once")] : []) + [(1, "1 s"), (3, "3 s"), (5, "5 s")])
                    }
                    if mix != "cue" {
                        choice("repeat", "Repeat", settings.binding(h, \.once, settings.s.once ?? false), [(false, "Until I stop"), (true, "Once")])
                    }
                }
                Section("What counts") { counts }
                Section {
                    Button {
                        Task {
                            guard await settings.ask("try", habit: h.rawValue) != nil else { return }
                            sent = true
                            try? await Task.sleep(for: .seconds(2))
                            sent = false
                        }
                    } label: { iconLabel(sent ? "checkmark.circle" : "play.circle", sent ? "Sent" : "Try it on your Mac") }
                }
            }
        }
        .navigationTitle(LocalizedStringKey(h.name))
        .listSectionSpacing(22)
        .animation(.easeInOut(duration: 0.25), value: settings.on(h).wrappedValue)  // the sections fold in and out
    }

    /// Or 12-19 picked B of three ("looks awful" on the capsule): a status card, like a live session; the whole card says whether it is watching.
    private var hero: some View {
        let on = settings.on(h).wrappedValue
        let waiting = settings.waiting(h)
        return HStack(spacing: 14) {  // one row (design pass 12-20: the two-row card was mostly empty space)
            Image(systemName: h.symbol).font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: 44).background(Circle().fill(on ? Color.white.opacity(0.2) : Color(.systemGray5)))
            HStack(spacing: 8) {  // Or 12-19: no description under it
                Circle().fill(on && !waiting ? Color.green : Color.secondary).frame(width: 8, height: 8)
                Text(waiting ? "Save your posture on the Mac first" : on ? "Watching" : "Not watching").font(.headline)
                    .lineLimit(2).contentTransition(.opacity)
            }
            Spacer(minLength: 8)
            Toggle("Watching", isOn: settings.on(h)).labelsHidden().tint(.white.opacity(0.35))
        }
        .padding(16)
        .foregroundStyle(on ? Color.white : Color.primary)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(on
            ? AnyShapeStyle(LinearGradient(colors: [Color.square, Color.square.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
            : AnyShapeStyle(Color(.secondarySystemGroupedBackground))))
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        .animation(.easeInOut(duration: 0.3), value: on)  // the card turns colour with the switch, never a jump
    }

    /// A few short values: the Mac's violet Segments (DESIGN.md §8), under the title so neither wraps.
    private func choice<T: Hashable>(_ icon: String, _ title: String, _ value: Binding<T>, _ options: [(T, String)]) -> some View {
        stacked(icon, title) { Segments(value: value, options: options) }
    }

    @ViewBuilder private var counts: some View {
        switch h {
        case .face:  // the guard's face steps (STEPS in nail_guard.py): a hand resting on a cheek is common
            choice("hand.tap", "Ignore touches shorter than", settings.binding(h, \.hold, 2), [(1, "1 s"), (2, "2 s"), (5, "5 s")])
        case .fingers, .nose:
            choice("hand.tap", "Ignore touches shorter than", settings.binding(h, \.hold, 0.5), [(0.5, "0.5 s"), (1, "1 s"), (2, "2 s")])
            if h == .nose {  // the Mac's "How close" (STEPS in nail_guard.py)
                choice("ruler", "How close", settings.binding(h, \.near, 0.10), [(0.06, "Touching"), (0.10, "Close"), (0.14, "Near")])
            }
        case .posture:
            choice("timer", "Slouched for at least", settings.binding(h, \.hold, 10), [(5, "5 s"), (10, "10 s"), (30, "30 s")])
            choice("figure.fall", "How much slouch", settings.binding(h, \.drop, 0.25), [(0.15, "Small"), (0.25, "Medium"), (0.35, "Big")])
        case .phone:
            choice("hand.raised.slash", "Hands off the Mac for", settings.binding(h, \.hands_off, 1), [(1, "1 s"), (2, "2 s"), (5, "5 s")])
        }
    }
}

// MARK: Settings

struct SettingsTab: View {
    @EnvironmentObject var settings: PhoneSettings

    var body: some View {
        NavigationStack {
            Form {
                Section("Habits") {
                    ForEach(Habit.allCases.filter { !(settings.s.hidden ?? []).contains($0.rawValue) }) { h in
                        NavigationLink { HabitPage(h: h) } label: {
                            item(h.symbol, h.name, (settings.s.habits[h.rawValue] ?? true) ? "On" : "Off")
                        }
                    }
                }
                Section {
                    NavigationLink { PhonePage() } label: {
                        item("checklist", "Apps that count", settings.s.phone_mode == "apps" ? "Chosen apps" : "Everything, except")
                    }
                } header: { Text("Phone") }

                Section {
                    NavigationLink { CuePage() } label: { item("bell", "Cue", cueSummary) }
                } header: { Text("On your Mac") }
                  footer: { if !settings.synced { Text("Open Mitto on your Mac, then pull down on Today.") } }

                Section {
                    NavigationLink { AppearancePage() } label: {
                        item("paintbrush", "Appearance", "\((Accent.themes.first { $0.0 == (settings.s.theme ?? "system") }?.1 ?? "System")) · \((Accent(rawValue: settings.s.accent ?? "") ?? .violet).name)")
                    }
                } header: { Text("App") }

                Section("Help") {  // Or 12-20: "add the Help pages to the iPhone too", as on the Mac
                    NavigationLink { WhatsNewPage() } label: { iconLabel("sparkles", "What’s New") }
                    NavigationLink { SupportPage() } label: { iconLabel("lifepreserver", "Support") }
                    NavigationLink { AboutPage() } label: { iconLabel("info.circle", "About") }
                }
            }
            .navigationTitle("Settings")
            .task { await settings.load() }
            .navigationDestination(item: $opened) { HabitPage(h: $0) }
            .navigationDestination(item: $page) { p in
                if p == "cue" { CuePage() } else if p == "appearance" { AppearancePage() } else if p == "news" { WhatsNewPage() } else if p == "support" { SupportPage() } else if p == "about" { AboutPage() } else if p == "apps" { AppsPage(allowed: false) } else { PhonePage() }
            }
        }
    }
    /// A row as on the Mac (Or 12-20 "like settings in mac"): the symbol itself in the accent, the value on the right.
    private func item(_ icon: String, _ title: String, _ value: String) -> some View {
        LabeledContent { Text(value) } label: { iconLabel(icon, title) }
    }
    @State private var opened: Habit? = {  // test only: "-settings -habit fingers" opens that page
        let a = ProcessInfo.processInfo.arguments
        return a.firstIndex(of: "-habit").flatMap { a.indices.contains($0 + 1) ? Habit(rawValue: a[$0 + 1]) : nil }
    }()
    @State private var page: String? = {  // test only: "-page cue" or "-page phone" opens that page
        let a = ProcessInfo.processInfo.arguments
        return a.firstIndex(of: "-page").flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil }
    }()

    private var cueSummary: String {
        settings.s.parts.map { ["pill": "Pill", "glow": "Notch glow", "edges": "Screen glow", "gray": "Gray and dim"][$0] ?? $0 }.joined(separator: " + ")  // audit 13: the Mac's words
    }

}

/// Or 12-20: System | Light | Dark and the colour (violet and five more); the Mac follows through settings.json.
struct AppearancePage: View {
    @EnvironmentObject var settings: PhoneSettings
    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {  // the Mac's pictures: a small window per mode
                    ForEach(Accent.themes, id: \.0) { mode, name in
                        let chosen = (settings.s.theme ?? "system") == mode
                        Button { settings.s.theme = mode == "system" ? nil : mode } label: {
                            VStack(spacing: 6) {
                                ThemePicture(mode: mode, chosen: chosen)
                                Text(name).font(.subheadline.weight(.medium)).foregroundStyle(chosen ? Color.angel : Color.primary)
                            }
                        }
                        .buttonStyle(.plain).frame(maxWidth: .infinity)
                        .accessibilityLabel(name).accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                .padding(.vertical, 8)
                stacked("paintpalette", "Color") {
                    Swatches(value: Binding(get: { Accent(rawValue: settings.s.accent ?? "") ?? .violet },
                                            set: { settings.s.accent = $0 == .violet ? nil : $0.rawValue }), options: Accent.swatches)
                }
            }
        }
        .navigationTitle("Appearance")
    }
}

/// A row's name with its symbol in the accent, as on the Mac (Or 12-20 "inside each section? more icons").
/// Every symbol sits in one 28 pt column (Or 12-20 "misaligned"), so all titles and what sits under them start at `iconIndent`.
func iconLabel(_ icon: String, _ title: String) -> some View {
    HStack(spacing: 12) {
        Image(systemName: icon).foregroundStyle(Color.angel).frame(width: 28)
        Text(LocalizedStringKey(title)).foregroundStyle(.primary)
    }
}
let iconIndent: CGFloat = 40

/// A title with its control under it (segments, swatches), the control starting under the title, not the symbol.
func stacked<C: View>(_ icon: String, _ title: String, @ViewBuilder _ control: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 12) {
        iconLabel(icon, title)
        control().padding(.leading, iconIndent)
    }
    .padding(.vertical, 6)
    .accessibilityElement(children: .contain).accessibilityLabel(title)
}

struct PhonePage: View {
    @EnvironmentObject var settings: PhoneSettings
    var body: some View {
        Form {
            Section {
                choice("apps", "Only the apps I choose")
                choice("strict", "Everything, except apps I allow")
                let allowed = settings.s.phone_mode != "apps"  // the chosen answer's apps, as on the Mac, under it
                NavigationLink { AppsPage(allowed: allowed) } label: {
                    LabeledContent { Text("\(((allowed ? settings.s.allowedApps : settings.s.apps) ?? []).count)") } label: {
                        iconLabel("app.badge.checkmark", allowed ? "Allowed apps" : "Your apps")
                    }
                }
            }
            Section {
                ForEach(Array((settings.s.phone_hours ?? []).enumerated()), id: \.offset) { i, hrs in
                    NavigationLink { HoursPage(i: i) } label: {
                        LabeledContent { Text(PhoneSettings.mode(hrs.mode)) } label: { iconLabel("clock", "\(PhoneSettings.days(hrs.days)) \(hrs.start)–\(hrs.end)") }
                    }
                }
                .onDelete { $0.sorted(by: >).forEach(settings.removeHours) }
                Button {
                    settings.s.phone_hours = (settings.s.phone_hours ?? []) + [PhoneHours()]
                    added = (settings.s.phone_hours?.count ?? 1) - 1
                } label: { iconLabel("plus.circle", "Add hours") }
            } header: { Text("Different at certain hours") }
        }
        .navigationTitle("Apps that count")
        .navigationDestination(item: $added) { HoursPage(i: $0) }
    }
    @State private var added: Int?  // a new row opens at once, so it is set where it was made

    private func choice(_ tag: String, _ title: String) -> some View {
        let on = (settings.s.phone_mode == "apps" ? "apps" : "strict") == tag
        return Button { settings.s.phone_mode = tag } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                iconLabel(on ? "largecircle.fill.circle" : "circle", title)  // a choice of one reads as radio, as on the Mac
                Spacer()
            }
        }
        .tint(.primary)  // the names read as names; the filled circle alone marks the choice
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One hours row, the Mac's row as a page: days, from, to, what beeps.
struct HoursPage: View {
    @EnvironmentObject var settings: PhoneSettings
    @Environment(\.dismiss) private var dismiss
    let i: Int
    var body: some View {
        Form {
            Section {
                Picker(selection: settings.hours(i, \.days)) {
                    Text("Weekdays").tag("weekdays")
                    Text("Weekend").tag("weekend")
                    Text("Every day").tag("every")
                } label: { iconLabel("calendar", "Days") }
                DatePicker(selection: settings.time(i, \.start), displayedComponents: .hourAndMinute) { iconLabel("sunrise", "From") }
                DatePicker(selection: settings.time(i, \.end), displayedComponents: .hourAndMinute) { iconLabel("sunset", "To") }
            }
            Section("Apps that count") {
                Picker("Apps that count", selection: Binding(get: { settings.hours(i, \.mode).wrappedValue == "apps" ? "apps" : "strict" },
                                                             set: { settings.hours(i, \.mode).wrappedValue = $0 })) {
                    Text("Only the apps I choose").tag("apps")
                    Text("Everything, except apps I allow").tag("strict")
                }
                .pickerStyle(.inline).labelsHidden()
            }
            Section {
                Button("Remove these hours", role: .destructive) { dismiss(); settings.removeHours(i) }
            }
        }
        .navigationTitle("Hours")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The Mac's Cue page, the same words in the same order (notch fit stays on the Mac: you fit it looking at the screen).
struct CuePage: View {
    @EnvironmentObject var settings: PhoneSettings
    /// One cue as a small picture of itself, as on the Mac (Or 12-21); a tap picks it, up to two (GuardSettings.pick).
    private func tile(_ p: String, _ name: String) -> some View {
        let parts = settings.s.parts, on = parts.contains(p)
        return Button { withAnimation(.snappy(duration: 0.2)) { settings.s.pick(p, !on) } } label: {
            VStack(spacing: 6) {
                CuePicture(parts: [p], color: settings.s.cueColor,
                           gray: true, dim: settings.s.safeDim, glow: settings.s.safeGlow)
                    .frame(width: 300).scaleEffect(0.5).frame(width: 150, height: 52)
                    .padding(4)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Color.angel : Color.clear, lineWidth: 2))
                HStack(spacing: 5) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.angel : Color.secondary)
                    Text(name).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(.primary)
                }
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
    var body: some View {
        Form {
            Section("When it catches you, show") {  // Or 12-21: the Mac's picture tiles, two by two
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    tile("pill", "Pill"); tile("glow", "Notch glow"); tile("edges", "Screen glow"); tile("gray", "Gray and dim")
                }
                .padding(.vertical, 6)
            }
            Section {
                let parts = settings.s.parts
                if parts.contains("glow") || parts.contains("edges") {  // Or 12-20: the glow's size, as on the Mac
                    stacked("light.max", "Glow size") {
                        Slider(value: Binding(get: { settings.s.safeGlow },
                                              set: { settings.s.glow = abs($0 - 1) < 0.05 ? nil : ($0 * 10).rounded() / 10 }), in: 0.5...1.8) {
                            Text("Glow size")
                        } minimumValueLabel: { Text("Smaller").font(.caption) } maximumValueLabel: { Text("Bigger").font(.caption) }
                    }
                }
                if parts.contains("gray") {
                    let dim = settings.s.safeDim
                    stacked("sun.min", "How dark") {
                        HStack {
                            Slider(value: Binding(get: { dim }, set: { settings.s.dim = ($0 * 20).rounded() / 20 }), in: 0...0.7)
                                .accessibilityLabel("Dim the screen")
                            Text(dim == 0 ? "Off" : "\(Int((dim * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                        }
                    }
                }
                if parts != ["gray"] {  // Or 12-20: the cue's colour, as on the Mac
                    stacked("paintpalette", "Color") {
                        HStack {
                            Swatches(value: Binding(get: { settings.s.cueColor ?? "orange" },
                                                    set: { settings.s.cueColor = $0 == "orange" ? nil : $0 }), options: CueColor.swatches)
                            ColorPicker("", selection: Binding(get: { CueColor.color(settings.s.cueColor) },
                                                               set: { settings.s.cueColor = CueColor.hex($0) }), supportsOpacity: false)  // Or 12-21: any colour
                                .labelsHidden().accessibilityLabel("Any colour")
                        }
                    }
                }
                Picker(selection: Binding(get: { settings.s.cueScreen ?? "active" }, set: { settings.s.cueScreen = $0 })) {
                    Text("Active screen").tag("active")  // audit 17: short enough for one line
                    Text("Mouse’s screen").tag("mouse")
                    Text("Main screen").tag("main")
                } label: { iconLabel("rectangle.on.rectangle", "Show the cue on") }
            }
        }
        .animation(.snappy(duration: 0.25), value: settings.s.parts)
        .navigationTitle("Cue")
    }
}

/// Choosing apps (Or 12-19, "Tick in app"): a grid of icons, as AppBlock and ScreenZen pick apps. Set up asks the Mac to
/// make the two automations with these apps in them; you add each with one tap, and the last step ticks itself when
/// one of your apps first reaches the Mac.
struct AppsPage: View {
    @EnvironmentObject var settings: PhoneSettings
    let allowed: Bool
    @State private var find = ""
    enum Step: Equatable { case idle, making, ready(URL, URL), failed(String) }
    @State private var step = Step.idle
    @State private var added: Set<Int> = []
    @State private var since: Date?
    @State private var now = Date()

    private var list: [PhoneApp] { allowed ? AppList.allowed : AppList.beep }
    private var ticked: [String] { (allowed ? settings.s.allowedApps : settings.s.apps) ?? [] }
    private func tick(_ id: String) {
        let t = ticked.contains(id) ? ticked.filter { $0 != id } : ticked + [id]
        let ordered = list.map(\.id).filter(t.contains)
        if allowed { settings.s.allowedApps = ordered } else { settings.s.apps = ordered }
        step = .idle
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 18) {
                    ForEach(list.filter { find.isEmpty || $0.name.localizedCaseInsensitiveContains(find) }) { a in
                        let on = ticked.contains(a.id)
                        Button { tick(a.id) } label: {
                            VStack(spacing: 6) {
                                icon(a)
                                    .opacity(on || ticked.isEmpty ? 1 : 0.4)  // DESIGN.md §8: chosen differs twice, ring + full colour
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(on ? Color.angel : .clear, lineWidth: 2.5).padding(-4))
                                    .overlay(alignment: .topTrailing) {
                                        if on {
                                            Image(systemName: "checkmark.circle.fill").font(.system(size: 20))
                                                .symbolRenderingMode(.palette).foregroundStyle(.white, Color.angel)
                                                .background(Circle().fill(Color(.systemBackground)).padding(1)).offset(x: 9, y: -9)
                                        }
                                    }
                                Text(a.name).font(.caption).lineLimit(1).foregroundStyle(on ? .primary : .secondary)
                            }
                            .frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(a.name).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 6)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) { setup.padding(.horizontal, 20).padding(.vertical, 12).background(.bar) }  // always in reach, below 40 icons
        .searchable(text: $find, prompt: "Find an app")
        .navigationTitle(allowed ? "Allowed apps" : "Your apps")
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { now = $0 }  // redraws the last step
    }

    private func icon(_ a: PhoneApp) -> some View {
        Group {
            if let url = Bundle.main.url(forResource: a.id, withExtension: "png", subdirectory: "Icons"), let img = UIImage(contentsOfFile: url.path) {
                Image(uiImage: img).resizable()
            } else {
                Rectangle().fill(Color(.systemGray4)).overlay(Text(a.name.prefix(1)).font(.title3.weight(.semibold)))
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private var names: (String, String) {
        allowed ? ("Mitto allowed on", "Mitto allowed off") : ("Mitto phone on", "Mitto phone off")
    }
    /// The first app message the Mac took after setup: the automations work.
    private var checked: Bool {
        guard let since, let ok = UserDefaults.standard.object(forKey: "lastOk") as? Date, ok > since else { return false }
        return History.all.first.map { $0.contains("(shortcut)") } ?? false
    }

    @ViewBuilder private var setup: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch step {
            case .idle:
                Button { make() } label: { Text("Set up on this iPhone").frame(maxWidth: .infinity) }
                    .buttonStyle(.angelProminent)
                    .disabled(ticked.isEmpty || !settings.synced)
                if !settings.synced || ticked.isEmpty {  // only why the button is off
                    Text(!settings.synced ? "Open Mitto on your Mac first." : "Tick at least one app.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
                }
            case .making:
                row(nil, "Your Mac is making your shortcuts…", busy: true)
            case .failed(let why):
                row(false, why)
                Button("Try again") { make() }.buttonStyle(.angel).padding(.top, 8)
            case .ready(let on, let off):
                row(true, "Your Mac made your shortcuts")
                ForEach(Array([(on, names.0), (off, names.1)].enumerated()), id: \.offset) { i, f in
                    Divider().padding(.leading, 34)
                    ShareLink(item: f.0) {
                        row(added.contains(i), "Add “\(f.1.replacingOccurrences(of: "Mitto ", with: ""))”, then turn it on", link: true)
                    }
                    .simultaneousGesture(TapGesture().onEnded { added.insert(i); since = since ?? Date() })
                }
                Divider().padding(.leading, 34)
                row(checked, checked ? "Working. Your Mac heard it." : "Open one of your apps to check")
            }
        }
        .padding(step == .idle ? 0 : 14)
        .background(step == .idle ? Color.clear : Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func row(_ done: Bool?, _ text: String, busy: Bool = false, link: Bool = false) -> some View {
        HStack(spacing: 12) {
            Group {
                if busy { ProgressView() }
                else { Image(systemName: done == true ? "checkmark.circle.fill" : done == false && !link ? "exclamationmark.circle" : "circle")
                        .foregroundStyle(done == true ? Color.angel : .secondary) }
            }
            .font(.title3).frame(width: 22)
            Text(text).foregroundStyle(link && done != true ? Color.angel : .primary)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
    }

    /// Asks the Mac, then waits up to 90 s for its two files (signing takes ~5 s each).
    private func make() {
        step = .making
        added = []
        Task {
            guard let id = await settings.ask(allowed ? "allowed" : "apps") else { step = .failed("Couldn’t reach iCloud. Are you online?"); return }
            for _ in 0..<45 {
                try? await Task.sleep(for: .seconds(2))
                guard let r = await Cloud.fetch(Cloud.made), r["id"] as? String == id else { continue }
                if let why = r["error"] as? String { step = .failed(why); return }
                guard let on = (r["on"] as? CKAsset)?.fileURL, let off = (r["off"] as? CKAsset)?.fileURL else { break }
                // The shortcut needs its own name and ending, or Shortcuts won't take it.
                let dir = FileManager.default.temporaryDirectory
                let a = dir.appendingPathComponent(names.0 + ".shortcut"), b = dir.appendingPathComponent(names.1 + ".shortcut")
                for (from, to) in [(on, a), (off, b)] { try? FileManager.default.removeItem(at: to); try? FileManager.default.copyItem(at: from, to: to) }
                step = .ready(a, b)
                return
            }
            step = .failed("Your Mac didn’t answer. Is it on, with Mitto open?")
        }
    }
}

/// The pause pop-up, in the middle of the screen (Or 12-19): how long, from one dropdown.
struct PauseSheet: View {
    let cancel: () -> Void
    let pick: (Int) -> Void
    @State private var minutes = 15
    var body: some View {
        VStack(spacing: 20) {
            Text("Pause watching").font(.title3.weight(.bold))
            Picker("For", selection: $minutes) {
                ForEach(PauseChoice.all, id: \.minutes) { Text($0.title).tag($0.minutes) }
            }
            .pickerStyle(.menu).tint(Color.angel)
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.tertiarySystemFill)))
            HStack(spacing: 10) {
                Button("Cancel", action: cancel).buttonStyle(.angel)
                Button("Pause") { pick(minutes) }.buttonStyle(.angelProminent)
            }
        }
        .padding(24).frame(width: 300)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(.systemBackground)))
        .shadow(color: .black.opacity(0.15), radius: 30, y: 10)
    }
}

// MARK: Help (Or 12-20: "add the Help pages to the iPhone too"), the Mac's three pages

struct WhatsNewPage: View {
    var body: some View {
        Form {
            ForEach(News.days, id: \.0) { day, lines in
                Section(day) { ForEach(lines, id: \.self) { iconLabel("sparkle", $0) } }
            }
        }
        .navigationTitle("What’s New")
    }
}

struct SupportPage: View {
    @EnvironmentObject var settings: PhoneSettings
    @State private var copied = false
    var body: some View {
        Form {
            Section {
                NavigationLink { LogPage() } label: { iconLabel("doc.text.magnifyingglass", "The log") }
                Button {  // the version, iOS and the settings, for a message about a problem
                    let json = (try? String(data: JSONEncoder().encode(settings.s), encoding: .utf8)) ?? ""
                    UIPasteboard.general.string = "Mitto \(AboutPage.version)\niOS \(UIDevice.current.systemVersion)\n\(json)"
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(2)); copied = false }
                } label: {
                    LabeledContent { Text(copied ? "Copied" : "Copy").foregroundStyle(Color.angel) } label: {
                        iconLabel("doc.on.clipboard", "Details for a problem report")
                    }
                }
                .tint(.primary)  // the name reads as a name; only Copy is in the accent
            }
            Section("Questions") {  // Or 12-20: the Mac's answers, each opens in place
                ForEach(Array(Questions.all.enumerated()), id: \.offset) { _, qa in
                    DisclosureGroup {
                        Text(qa.1).font(.subheadline).foregroundStyle(.primary)
                    } label: { iconLabel("questionmark.circle", qa.0) }
                }
            }
        }
        .navigationTitle("Support")
    }
}

/// What the iPhone tried, newest first: each message to the Mac and how it went.
struct LogPage: View {
    var body: some View {
        List(Array(History.all.enumerated()), id: \.offset) { _, line in
            Text(line).font(.footnote.monospaced()).foregroundStyle(.secondary)
        }
        .overlay { if History.all.isEmpty { ContentUnavailableView("Nothing yet", systemImage: "doc.text") } }
        .navigationTitle("The log")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AboutPage: View {
    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }
    var body: some View {
        VStack(spacing: 10) {
            Image("AboutIcon").resizable().frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text("Mitto").font(.title2.bold())
            Text("Version \(AboutPage.version)").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 80)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}
