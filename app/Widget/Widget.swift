import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let file: TodayFile?
}

/// The app reloads this after every sound (Store.publishToday); the second entry zeroes the counts at midnight.
/// shortcut: macOS budgets reloads (about 40-70 a day); past that the widget lags until the next allowed reload.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), file: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: Date(), file: TodayFile.read())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date(), file = TodayFile.read()
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? now
        completion(Timeline(entries: [Entry(date: now, file: file), Entry(date: midnight, file: file)], policy: .atEnd))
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
    }
}
