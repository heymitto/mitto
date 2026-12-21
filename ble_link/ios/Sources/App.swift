// Mitto (iPhone). Two actions for Shortcuts, "Phone app opened/closed", and one calm screen; every
// attempt (time, state, how, ms, or the error) is kept under "Something wrong?".
import AppIntents
import SwiftUI

enum PhoneState: String, AppEnum {
    case open, closed
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Phone state"
    static var caseDisplayRepresentations: [PhoneState: DisplayRepresentation] = [
        .open: "open", .closed: "closed",
    ]
}

struct PhoneAppOpened: AppIntent {
    static var title: LocalizedStringResource = "Phone app opened"
    static var description = IntentDescription("Tells Mitto on your Mac that a phone app opened.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        _ = await tellMac(PhoneState.open.rawValue, from: "shortcut")
        return .result()
    }
}

struct PhoneAppClosed: AppIntent {
    static var title: LocalizedStringResource = "Phone app closed"
    static var description = IntentDescription("Tells Mitto on your Mac that the phone app closed.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult {
        _ = await tellMac(PhoneState.closed.rawValue, from: "shortcut")
        return .result()
    }
}

struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PhoneAppOpened(), phrases: ["Phone app opened in \(.applicationName)"],
                    shortTitle: "Phone app opened", systemImageName: "iphone")
        AppShortcut(intent: PhoneAppClosed(), phrases: ["Phone app closed in \(.applicationName)"],
                    shortTitle: "Phone app closed", systemImageName: "iphone.slash")
    }
}

@main
struct PilotApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    init() {  // test only: -testAway skips the home Wi-Fi path until -testHome
        let a = ProcessInfo.processInfo.arguments
        if a.contains("-testAway") { UserDefaults.standard.set(true, forKey: "testAway") }
        if a.contains("-testHome") { UserDefaults.standard.removeObject(forKey: "testAway") }
    }
    var body: some Scene { WindowGroup { RootView() } }
}
