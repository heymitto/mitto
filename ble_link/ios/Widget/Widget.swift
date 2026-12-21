// The iPhone widget (board 5A, in the phone's language): the Mac's counts, from one record in your private iCloud
// that the Mac app saves (Store.cloudSoon). Same view as the Mac widget (app/Shared/Today.swift).
import CloudKit
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let file: TodayFile?
}

/// Or 12-16 "make fingers and nose update live on the phone too": the Mac sends "content changed" straight to this
/// widget (an iOS 26 widget push, with its own budget; the app's silent pushes were held back by iOS, 3 saves and
/// none arrived in 3 min). The widget's push address goes to iCloud, where the Mac reads it (Store.pushWidget).
struct TodayPush: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        UserDefaults.standard.set(pushInfo.token.map { String(format: "%02x", $0) }.joined(), forKey: "pushToken")
        Task { await sendToken() }
    }
}

/// Saves the push address to iCloud once per new address; also tried on every read, in case iOS ended the first try.
func sendToken() async {
    let d = UserDefaults.standard
    guard let token = d.string(forKey: "pushToken"), token != d.string(forKey: "tokenSent") else { return }
    let r = CKRecord(recordType: "WidgetToken", recordID: .init(recordName: "widget-token"))
    r["token"] = token
    do {
        let (saved, _) = try await CKContainer(identifier: TodayFile.container).privateCloudDatabase
            .modifyRecords(saving: [r], deleting: [], savePolicy: .allKeys)
        if case .failure(let e)? = saved.values.first { throw e }
        d.set(token, forKey: "tokenSent")
    } catch {
        d.set("token: \(error)", forKey: "lastError")
    }
}

/// The last record read, for when iCloud cannot be reached.
func fetchToday() async -> TodayFile? {
    let cache = UserDefaults.standard
    cache.set(Date(), forKey: "lastTry")  // read back with devicectl when the phone disagrees with the Mac
    await sendToken()
    do {
        let r = try await CKContainer(identifier: TodayFile.container).privateCloudDatabase.record(for: .init(recordName: "today"))
        if let json = r["json"] as? String { cache.set(json, forKey: "today") }
        cache.removeObject(forKey: "lastError")
    } catch {
        cache.set("\(error)", forKey: "lastError")
    }
    return cache.string(forKey: "today").flatMap { try? JSONDecoder().decode(TodayFile.self, from: Data($0.utf8)) }
}

/// The app reloads this when iCloud says the Mac saved (Sources/Live.swift); the hourly refresh is the fallback.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), file: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        Task { completion(Entry(date: Date(), file: await fetchToday())) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let now = Date(), file = await fetchToday()
            let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? now
            completion(Timeline(entries: [Entry(date: now, file: file), Entry(date: midnight, file: file)],
                                policy: .after(now.addingTimeInterval(60 * 60))))
        }
    }
}

/// Small: today (5A). Medium: today and this week (5C).
struct FamilyView: View {
    @Environment(\.widgetFamily) var family
    let file: TodayFile?
    let now: Date
    var body: some View {
        if family == .systemMedium { WeekView(file: file, now: now) } else { TodayView(file: file, now: now) }
    }
}

@main
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { e in
            FamilyView(file: e.file, now: e.date).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Sounds today, per habit, and this week.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .pushHandler(TodayPush.self)
    }
}
