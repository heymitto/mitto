// How the Mac takes the iPhone's settings (PhoneSync.swift); here, with no app code, so Tests/MergeTests.swift can run it.
import Foundation

extension GuardSettings {
    /// What only the Mac can set: the iPhone's copy of these may be old, so the Mac's win.
    static func keepMacOnly(_ phone: GuardSettings, _ mac: GuardSettings) -> GuardSettings {
        var s = phone
        s.fitW = mac.fitW; s.fitH = mac.fitH; s.keys = mac.keys
        s.camera = mac.camera; s.camera_index = mac.camera_index; s.pauseApps = mac.pauseApps
        return s
    }

    /// The phone's copy over the Mac's, key by key: only what the phone changed since `base` (what iCloud held before),
    /// so a change made on the Mac in the same 5 s stays. No base yet (the Mac just started): the phone's copy whole.
    static func merge(base: GuardSettings?, phone: GuardSettings, mac: GuardSettings) -> GuardSettings {
        guard let base, let b = json(base), let p = json(phone), let m = json(mac),
              let d = try? JSONSerialization.data(withJSONObject: mergeObject(b, p, m)),
              let out = try? JSONDecoder().decode(GuardSettings.self, from: d) else { return keepMacOnly(phone, mac) }
        return keepMacOnly(out, mac)
    }
    private static func json(_ s: GuardSettings) -> [String: Any]? {
        (try? JSONEncoder().encode(s)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    private static func mergeObject(_ b: [String: Any], _ p: [String: Any], _ m: [String: Any]) -> [String: Any] {
        var out = m
        for k in Set(p.keys).union(b.keys) {
            if let pd = p[k] as? [String: Any], let md = m[k] as? [String: Any] {
                out[k] = mergeObject(b[k] as? [String: Any] ?? [:], pd, md)
            } else if !same(p[k], b[k]) {
                out[k] = p[k]
            }
        }
        return out
    }
    private static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) { case (nil, nil): return true; case let (a?, b?): return (a as AnyObject).isEqual(b); default: return false }
    }
}
