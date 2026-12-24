// One Bluetooth message, shared by the iPhone app (writes it) and the Mac helper (checks it):
//   <state>|<iPhone ms>|<HMAC-SHA256 of "<state>|<ms>" with the Mac's key, hex>
// The key never travels: a device that records the air learns nothing it can sign with (audit 12-14).
import CryptoKit
import Foundation

func signature(_ body: String, key: String) -> String {
    HMAC<SHA256>.authenticationCode(for: Data(body.utf8), using: SymmetricKey(data: Data(key.utf8)))
        .map { String(format: "%02x", $0) }.joined()
}

func signedMessage(_ state: String, ms: Int, key: String) -> String {
    "\(state)|\(ms)|\(signature("\(state)|\(ms)", key: key))"
}

enum Verdict: Equatable { case ok(state: String, ms: Double), drop(String) }

/// The state, or why the message is dropped. A key shorter than the guard makes (an emptied file) is no key. `after`: the newest time already taken, so a recorded message
/// sent again is dropped; more than 60 s off this Mac's clock, either way, is dropped too.
func check(_ text: String, key: String?, now: Double, after: Double) -> Verdict {
    let parts = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3, parts[0] == "open" || parts[0] == "closed", let ms = Double(parts[1]) else {
        return .drop("ignored a bad message")
    }
    guard let key, key.count >= 32, same(parts[2], signature("\(parts[0])|\(parts[1])", key: key)) else {
        return .drop("ignored a message without a good signature")
    }
    guard abs(now - ms / 1000) <= 60, ms > after else { return .drop("dropped an old, repeated or future-dated \(parts[0])") }
    return .ok(state: parts[0], ms: ms)
}

/// Constant time: how much of a signature matches never shows in how long the check takes.
private func same(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    return x.count == y.count && zip(x, y).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
}
