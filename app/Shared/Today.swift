// Shared by the app and its widget (board 5A, Or 12-13 "5a", saved column off): today's sounds per habit.
// The app writes today.json to the shared folder whenever a count or a habit switch changes; the widget only reads it.
import SwiftUI

enum Habit: String, CaseIterable, Identifiable {
    case fingers, nose, face, phone, posture
    var id: String { rawValue }
    var name: String { self == .fingers ? "Mouth" : rawValue.capitalized }  // Or 12-20: "Mouth and Nose", discreet on the notch; data keys stay
    var symbol: String {
        switch self {
        case .fingers: return "mouth"
        case .nose: return "nose"
        case .face: return "face.dashed"
        case .phone: return "iphone"
        case .posture: return "figure.stand"
        }
    }
}

/// The day the counts belong to, "yyyy-MM-dd" in the device's time zone. Always Gregorian with plain digits: an
/// iPhone set to the Hebrew calendar would otherwise write 5787-… and never match the Mac's day.
func dayKey(_ d: Date = Date()) -> String {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian)
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

struct TodayFile: Codable, Equatable {
    var day: String
    var counts: [String: Int]
    var shown: [String]  // in the menu, in menu order
    var on: [String]  // of those, the ones watched now
    // The medium widget's right side (board 5C): sounds per habit over the last 7 days, and the 7 before (nil: no
    // record that week). Optional so a file written before 12-16 still reads.
    // shortcut: past midnight the window is yesterday's until the next sound rewrites it; fine for a weekly total.
    var week: [String: Int]? = nil
    var lastWeek: [String: Int]? = nil
    var paused: Bool? = nil  // the iPhone app's Pause / Resume (12-19)
    var until: Date? = nil  // when a pause ends on its own (nil: until resumed)

    static let group = "QAM2ST2PHQ.dev.nailguard"
    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("today.json")
    }
    /// The iPhone widget's copy (Or's private iCloud; CloudKit's development side while both apps are debug builds).
    static let container = "iCloud.dev.nailguard.link"
    static func read() -> TodayFile? { url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(TodayFile.self, from: $0) } }
}

/// -1 quieter, 0 about the same, 1 busier: a quarter off and at least 2 sounds apart (menu, Settings, widget).
func trend(_ n: Double, _ usual: Double) -> Int {
    n <= usual * 0.75 && usual - n >= 2 ? -1 : n >= usual * 1.25 && n - usual >= 2 ? 1 : 0
}

/// The small widget: "Today", a row per watched habit (or one that sounded today) with its sounds. Habits switched off are
/// not named (Or 12-16 "no need for writing whats off inside the widget").
struct TodayView: View {
    let file: TodayFile?
    let now: Date

    var body: some View {
        let shown = file.map { f in f.shown.compactMap(Habit.init) } ?? Habit.allCases
        let fresh = file?.day == dayKey(now)  // past midnight the file still holds yesterday until the next sound
        // A habit switched off after it sounded today keeps its row, so the numbers match the menu's (Or 12-16).
        let on = shown.filter { file?.on.contains($0.rawValue) ?? true || (fresh && file?.counts[$0.rawValue] ?? 0 > 0) }
        VStack(alignment: .leading, spacing: 0) {
            Text("Today").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.bottom, 4)
            ForEach(on) { h in
                let n = fresh ? file?.counts[h.rawValue] ?? 0 : 0
                HStack(spacing: 8) {
                    Image(systemName: h.symbol).font(.system(size: 12)).frame(width: 16)
                    Text(LocalizedStringKey(h.name)).font(.system(size: 13))
                    Spacer(minLength: 4)
                    Text("\(n)").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                }
                .frame(height: 24)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(String(localized: String.LocalizationValue(h.name))), \(n) today")
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The medium widget (board 5C, saved column off): today on the left, this week's sounds on the right.
struct WeekView: View {
    let file: TodayFile?
    let now: Date

    var body: some View {
        let shown = file.map { f in f.shown } ?? Habit.allCases.map(\.rawValue)
        let n = shown.reduce(0) { $0 + (file?.week?[$1] ?? 0) }
        let last = file?.lastWeek.map { w in shown.reduce(0) { $0 + (w[$1] ?? 0) } }
        let line: LocalizedStringKey = last.map { ["Quieter than last week.", "About the same as last week.", "Busier than last week."][trend(Double(n), Double($0)) + 1] } ?? "No last week yet."
        HStack(spacing: 14) {
            TodayView(file: file, now: now)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text("This week").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.bottom, 4)
                Text("\(n)").font(.system(size: 26, weight: .bold)).monospacedDigit()
                Text(line).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(width: 104, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("This week") + Text(", \(n). ") + Text(line))
        }
    }
}
