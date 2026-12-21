import Foundation

/// The next 06:00: today's when it is still ahead (a pause pressed at 00:30 ends this morning), else tomorrow's.
func nextMorning(after now: Date = Date(), calendar cal: Calendar = .current) -> Date {
    let today = cal.date(bySettingHour: 6, minute: 0, second: 0, of: now)!
    return today > now ? today : cal.date(byAdding: .day, value: 1, to: today)!
}
