// The widget, kept up to date (Or 12-16 "make the phone widget update live"): iCloud sends this app a silent push
// each time the Mac saves today's counts; the app asks the widget to read them again.
// shortcut: iOS decides when a silent push arrives and caps widget reloads (about 40-70 a day), so on a busy day
// the widget can still lag; a push it drops is caught by the widget's own hourly refresh.
import CloudKit
import UIKit
import WidgetKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        app.registerForRemoteNotifications()
        WidgetCenter.shared.reloadAllTimelines()  // opening the app redraws the widget, e.g. right after an update
        let sub = CKQuerySubscription(recordType: "Today", predicate: NSPredicate(value: true), subscriptionID: "today-changed",  // not "today": a subscription is a record too, and that name is taken
                                      options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true  // silent: nothing shows, the app wakes
        sub.notificationInfo = info
        Task {
            do {
                _ = try await CKContainer(identifier: TodayFile.container).privateCloudDatabase.save(sub)
                History.add("widget push: on")
            } catch {
                History.add("widget push FAILED: \(error.localizedDescription)")
            }
        }
        return true
    }

    func application(_: UIApplication, didReceiveRemoteNotification _: [AnyHashable: Any],
                     fetchCompletionHandler done: @escaping (UIBackgroundFetchResult) -> Void) {
        UserDefaults.standard.set(Date(), forKey: "lastPush")  // read back with devicectl to measure the delay
        WidgetCenter.shared.reloadAllTimelines()
        done(.newData)
    }
}
