// The iPhone app's settings and asks, through iCloud (Shared/Cloud.swift). Every 2 s: read both records, take the
// phone's settings (keeping what only this Mac can set), do a new ask once, and send this Mac's settings when they
// changed here.
// shortcut: polling, 2 small reads every 2 s; move to a CloudKit subscription if iCloud ever throttles it (requestRateLimited in the log).
import CloudKit
import Foundation

extension Store {
    private static var inCloud: GuardSettings?  // what iCloud holds as far as this Mac knows
    private static var busy = false
    private static var again = false  // a nudge came during a sync: run once more right after

    /// iCloud pushes this Mac a silent note when the phone writes Settings or Ask. Saving an existing id again is harmless.
    func subscribe() async {
        let subs = ["Settings", "Ask"].map { type -> CKSubscription in
            let s = CKQuerySubscription(recordType: type, predicate: NSPredicate(value: true), subscriptionID: "mac-\(type)",
                                        options: [.firesOnRecordCreation, .firesOnRecordUpdate])
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            s.notificationInfo = info
            return s
        }
        do { _ = try await Cloud.db.modifySubscriptions(saving: subs, deleting: []) } catch {
            NSLog("nail-guard: iCloud nudges not set up, the 2 s check still runs: \(error)")
        }
    }
    private static var soon: Task<Void, Never>?

    /// A change made on the Mac goes to the phone now, not at the next 5 s tick.
    func syncPhoneSoon() {
        Store.soon?.cancel()
        Store.soon = Task { try? await Task.sleep(for: .seconds(0.5)); if !Task.isCancelled { await syncPhone() } }
    }

    func syncPhone() async {
        guard AppDelegate.preview == nil else { return }
        guard !Store.busy else { Store.again = true; return }
        Store.busy = true
        defer {
            Store.busy = false
            if Store.again { Store.again = false; Task { await syncPhone() } }
        }
        let d = UserDefaults.standard
        let r: CKRecord?
        do { r = try await Cloud.read(Cloud.settings) } catch {
            NSLog("nail-guard: iPhone settings not read: \(error)")  // offline: never write over what could not be read
            return
        }
        if let r, let cloud = Cloud.decode(r) {
            if r.recordChangeTag != d.string(forKey: "cloudTag"), r["from"] as? String == "phone" {
                await MainActor.run { self.settings = GuardSettings.merge(base: Cloud.decode(r, "base"), phone: cloud, mac: self.settings) }
            }
            d.set(r.recordChangeTag, forKey: "cloudTag")
            Store.inCloud = cloud
        }
        let now = await MainActor.run { settings }
        if now != Store.inCloud {
            do {
                // Only over the copy just read: if the phone wrote since, this fails and the next tick merges it first.
                let saved = try await Cloud.save(Cloud.settingsRecord(now, from: "mac", onto: r), policy: .ifServerRecordUnchanged)
                Store.inCloud = now
                d.set(saved.recordChangeTag, forKey: "cloudTag")
            } catch let e as CKError where e.code == .serverRecordChanged {
                NSLog("nail-guard: the iPhone wrote first; its settings are merged on the next tick")
            } catch {
                NSLog("nail-guard: settings for the iPhone not saved: \(error)")
            }
        }
        if let a = await Cloud.fetch(Cloud.ask), let id = a["id"] as? String, id != d.string(forKey: "askDone") {
            d.set(id, forKey: "askDone")
            // An ask left from before this Mac started is old news (a pause asked yesterday).
            let fresh = (a.modificationDate ?? .distantPast).timeIntervalSinceNow > -120
            let what = a["what"] as? String ?? ""
            await MainActor.run { if fresh { self.doAsk(what, habit: a["habit"] as? String, id: id) } }
        }
    }

    func doAsk(_ what: String, habit: String?, id: String) {
        switch what {
        case _ where what.hasPrefix("pause:"): pause(for: Double(Int(what.dropFirst(6)) ?? 60) * 60)
        case "resume": resume()
        case "try":
            let h = habit.flatMap(Habit.init) ?? .fingers
            CueController.shared.tryIt(h, sound: settings.sounds[h.rawValue] ?? "")
        case "play":  // audit 14: the iPhone plays a habit's sound here, where it will ring
            Store.play(settings.sounds[habit ?? ""] ?? "")
        case "apps", "allowed":
            let allowed = what == "allowed"
            let ids = (allowed ? settings.allowedApps : settings.apps) ?? []
            let list = allowed ? AppList.allowed : AppList.beep
            Connect.shared.send(allowed: allowed, apps: list.filter { ids.contains($0.id) }, forPhone: id)
        default: NSLog("nail-guard: unknown ask from the iPhone: \(what)")
        }
    }
}
