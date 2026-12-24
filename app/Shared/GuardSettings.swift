// settings.json: the Mac's settings, shared with the iPhone app (Or 12-19: every setting on the phone too, synced).
import Foundation

/// settings.json, read live by the guard (load_settings in nail_guard.py). Same keys, same values.
struct GuardSettings: Codable, Equatable {
    var habits: [String: Bool] = Dictionary(uniqueKeysWithValues: Habit.allCases.map { ($0.rawValue, true) })
    var mix = "cue_sound"  // cue_sound | cue | sound
    var cue = "pill"  // pill | glow | screen (gray and dim; only this app reads it)
    var sounds = ["fingers": "/System/Library/Sounds/Funk.aiff", "nose": "/System/Library/Sounds/Funk.aiff", "face": "/System/Library/Sounds/Funk.aiff",
                  "phone": "/System/Library/Sounds/Sosumi.aiff", "posture": "/System/Library/Sounds/Submarine.aiff"]
    var phone_mode = "apps"  // apps | unlocked | strict (Settings › Phone, board 3A)
    var phone_hours: [PhoneHours]? = nil  // hours with their own mode; the guard reads them (phone_mode_now)
    var hidden: [String]? = nil  // taken out of the menu in Settings › Habits; optional so older files still decode
    // Settings › Sound & cue and General (Or 12-15). Optional for the same reason; nil = the default.
    var wait: Double? = nil  // 1 | 3 | 5 s from the cue to the first sound (guard reads it)
    var once: Bool? = nil  // true: one sound per run (guard reads it)
    var gray: Bool? = nil  // the "screen" cue takes the colour out (default on)
    var alsoScreen: Bool? = nil  // pill or glow, plus gray and dim once it sounds (default off: Or 12-15 "separate")
    var dim: Double? = nil  // 0...0.7: how much darker the screen gets while it sounds (default 0.3)
    var fitW: Double? = nil  // Notch fit: points added to the measured notch width, -10...10
    var fitH: Double? = nil  // and to its height
    var keys: [String: Key]? = nil  // the four shortcuts, by action
    var apps: [String]? = nil  // bundle ids ticked on the Mac that beep (Settings › Phone); none chosen for you
    var allowedApps: [String]? = nil  // bundle ids ticked on the Mac that Strict allows
    var per: [String: PerHabit]? = nil  // each habit page (12-16); nil values = the shared ones above (guard reads it)
    var camera: String? = nil  // Settings › General › Camera, by name: plug order changes the number
    var camera_index: Int? = nil  // that camera's number for the guard, worked out here (guard reads it)
    var pauseApps: [String]? = nil  // bundle ids: watching pauses while one of them is in front
    var cueScreen: String? = nil  // active (default) | mouse | main: where the cue, gray and dim show
    var theme: String? = nil  // system (nil) | light | dark: both apps (Settings › General › Appearance)
    var accent: String? = nil  // Accent: violet (nil) and five more; both apps
    var cueColor: String? = nil  // an Accent for the notch cue's symbol, line and glow; nil = orange
    var glow: Double? = nil  // the glow's size, 0.5...1.8 (Or 12-20 "how big, small"); nil = 1
    var cues: [String]? = nil  // up to two of pill | glow | edges | gray (Or 12-21); nil = cue + alsoScreen
}

/// What the guard and its helpers start with: a short fixed list, never the app's whole environment (audit 12-23:
/// a PYTHONPATH or DYLD_ value set for the login session would load other code into the process that holds the
/// camera). Tools are found in the system folders only.
func cleanEnvironment(_ env: [String: String]) -> [String: String] {
    let keep: Set = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "SHELL", "__CF_USER_TEXT_ENCODING"]
    return env.filter { keep.contains($0.key) }.merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 }
}

extension GuardSettings {
    static let cueParts = ["pill", "glow", "edges", "gray"]
    /// The cue's parts, up to two (Or 12-21 "glow+progressbar or glow+graydim"); older files: cue + alsoScreen.
    /// A file edited by hand or an older phone can hold anything: unknown names and repeats are dropped, the pill
    /// and the notch glow never both stay, two at most, and never none (a habit always shows something).
    var parts: [String] {
        var c: [String] = []
        for p in cues ?? [] where Self.cueParts.contains(p) && !c.contains(p) {
            if (p == "pill" || p == "glow") && (c.contains("pill") || c.contains("glow")) { continue }
            if c.count < 2 { c.append(p) }
        }
        if !c.isEmpty { return c }
        if cue == "screen" { return ["gray"] }
        return [Self.cueParts.contains(cue) ? cue : "pill"] + (alsoScreen == true ? ["gray"] : [])
    }
    /// The sliders' own limits, kept when the number came from a file or the phone (dim 1 would black the screen out).
    var safeDim: Double { min(0.7, max(0, dim ?? 0.3)) }
    var safeGlow: Double { min(1.8, max(0.5, glow ?? 1)) }
    var safeFitW: Double { min(10, max(-10, fitW ?? 0)) }
    var safeFitH: Double { min(10, max(-10, fitH ?? 0)) }

    /// One part on or off. Two at most: a third replaces the older one; the pill and the notch glow share the
    /// notch, so each replaces the other. The last part stays on, so a habit always shows something.
    mutating func pick(_ p: String, _ on: Bool) {
        var c = parts
        if on {
            guard !c.contains(p) else { return }
            if p == "pill" || p == "glow" { c.removeAll { $0 == "pill" || $0 == "glow" } }
            if c.count >= 2 { c.removeFirst() }
            c.append(p)
        } else {
            guard c.count > 1 else { return }
            c.removeAll { $0 == p }
        }
        cues = c
    }
}

/// One habit page's own values. Steps and defaults are the guard's (STEPS in nail_guard.py; run.sh for hands off).
struct PerHabit: Codable, Equatable {
    var mix: String?, wait: Double?, once: Bool?
    var hold: Double?, near: Double?, drop: Double?, hands_off: Double?
}

/// Hours with their own phone mode, e.g. weekdays 09:00-18:00 strict. Past midnight belongs to the start day.
struct PhoneHours: Codable, Equatable {
    var days = "weekdays", start = "09:00", end = "18:00", mode = "strict"  // days: every | weekdays | weekend
}

/// A shortcut: Carbon key code and modifiers, and how it is written ("⌃⌥⌘N").
struct Key: Codable, Equatable {
    var code: UInt32, mods: UInt32, label: String
    static let actions = ["pause", "posture", "wrong", "missed"]  // HotKeys ids 1...4
    static let defaults: [String: Key] = [  // Control-Option-Command (6400) + N, P, F, M
        "pause": Key(code: 45, mods: 6400, label: "⌃⌥⌘N"), "posture": Key(code: 35, mods: 6400, label: "⌃⌥⌘P"),
        "wrong": Key(code: 3, mods: 6400, label: "⌃⌥⌘F"), "missed": Key(code: 46, mods: 6400, label: "⌃⌥⌘M")]
}

