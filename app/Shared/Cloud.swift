// What the iPhone app and the Mac share through your private iCloud (Or 12-19: "build it all"): the settings, one
// ask at a time from the phone (pause, try a cue, make the app shortcuts), and the shortcuts the Mac made for it.
import CloudKit
import Foundation

struct PhoneApp: Identifiable, Hashable {
    let id: String  // bundle id
    let name: String
}

enum AppList {
    // shortcut: bundle ids typed from Apple/App Store records, not read off a phone; a wrong id only means that
    // app never triggers. Read them from a phone (devicectl device info apps) if one is reported missing.
    static let beep: [PhoneApp] = [
        ("com.burbn.instagram", "Instagram"), ("com.zhiliaoapp.musically", "TikTok"), ("com.google.ios.youtube", "YouTube"),
        ("net.whatsapp.WhatsApp", "WhatsApp"), ("com.facebook.Facebook", "Facebook"), ("com.atebits.Tweetie2", "X"),
        ("com.reddit.Reddit", "Reddit"), ("com.toyopagroup.picaboo", "Snapchat"), ("com.burbn.barcelona", "Threads"),
        ("pinterest", "Pinterest"), ("com.linkedin.LinkedIn", "LinkedIn"), ("ph.telegra.Telegraph", "Telegram"),
        ("com.hammerandchisel.discord", "Discord"), ("com.facebook.Messenger", "Messenger"), ("com.netflix.Netflix", "Netflix"),
        ("tv.twitch", "Twitch"), ("com.apple.mobilesafari", "Safari"), ("com.google.chrome.ios", "Chrome"),
        ("com.apple.MobileSMS", "Messages"), ("com.apple.mobilemail", "Mail"), ("com.google.Gmail", "Gmail"),
        ("com.spotify.client", "Spotify"), ("com.cardify.tinder", "Tinder"), ("co.hinge.mobile.ios", "Hinge"),
        ("com.moxco.bumble", "Bumble"), ("com.amazon.Amazon", "Amazon"), ("com.apple.news", "News"),
    ].map { PhoneApp(id: $0.0, name: $0.1) }
    static let allowed: [PhoneApp] = [
        ("com.apple.Maps", "Maps"), ("com.google.Maps", "Google Maps"), ("com.waze.iphone", "Waze"),
        ("com.apple.mobilecal", "Calendar"), ("com.apple.mobilephone", "Phone"), ("com.apple.mobiletimer", "Clock"),
        ("com.apple.Music", "Music"), ("com.spotify.client", "Spotify"), ("com.apple.podcasts", "Podcasts"),
        ("com.apple.mobilenotes", "Notes"), ("com.apple.reminders", "Reminders"), ("com.apple.Passbook", "Wallet"),
        ("com.apple.camera", "Camera"), ("com.apple.weather", "Weather"), ("com.apple.MobileSMS", "Messages"),
    ].map { PhoneApp(id: $0.0, name: $0.1) }
}

/// Or 12-19 "a dropdown menu 2,5,10,15,30,60,2h,3h,6h,12h,24h": the pause lengths, for the Mac's menu and the iPhone's.
enum PauseChoice {
    static let all: [(title: String, minutes: Int)] = [
        ("2 min", 2), ("5 min", 5), ("10 min", 10), ("15 min", 15), ("30 min", 30), ("1 hour", 60),
        ("2 hours", 120), ("3 hours", 180), ("6 hours", 360), ("12 hours", 720), ("24 hours", 1440),
    ]
}

/// Records in the private database of iCloud.dev.nailguard.link, beside "today".
enum Cloud {
    static var db: CKDatabase { CKContainer(identifier: TodayFile.container).privateCloudDatabase }
    /// {json: GuardSettings, from: "mac" | "phone", base: the copy the phone started from}. The Mac takes only what the
    /// phone changed from its base (GuardSettings.merge), so a change made on the Mac meanwhile stays.
    static let settings = CKRecord.ID(recordName: "settings")
    /// {id, what: pause | resume | tomorrow | try | apps | allowed, habit}. The Mac does each id once.
    static let ask = CKRecord.ID(recordName: "ask")
    /// {id: the ask it answers, on, off: CKAsset .shortcut files}, or {id, error}.
    static let made = CKRecord.ID(recordName: "made")

    /// The saved record, with its new change tag. `.ifServerRecordUnchanged` fails if someone wrote since `r` was read.
    @discardableResult
    static func save(_ r: CKRecord, policy: CKModifyRecordsOperation.RecordSavePolicy = .allKeys) async throws -> CKRecord {
        let (saved, _) = try await db.modifyRecords(saving: [r], deleting: [], savePolicy: policy)
        guard let result = saved.values.first else { throw CKError(.internalError) }
        return try result.get()
    }
    static func fetch(_ id: CKRecord.ID) async -> CKRecord? { try? await read(id) }
    /// nil only when the record does not exist yet; offline and other errors throw, so a failed read is never "empty".
    static func read(_ id: CKRecord.ID) async throws -> CKRecord? {
        do { return try await db.record(for: id) } catch let e as CKError where e.code == .unknownItem { return nil }
    }

    /// Onto `r`, the record as last read, when there is one: then a conditional save knows what it replaces.
    static func settingsRecord(_ s: GuardSettings, from: String, base: GuardSettings? = nil, onto r: CKRecord? = nil) -> CKRecord {
        let r = r ?? CKRecord(recordType: "Settings", recordID: settings)
        let json = { (s: GuardSettings) in (try? JSONEncoder().encode(s)).map { String(decoding: $0, as: UTF8.self) } }
        r["json"] = json(s)
        r["base"] = base.flatMap(json)
        r["from"] = from
        return r
    }
    static func decode(_ r: CKRecord, _ key: String = "json") -> GuardSettings? {
        (r[key] as? String).flatMap { try? JSONDecoder().decode(GuardSettings.self, from: Data($0.utf8)) }
    }
}
