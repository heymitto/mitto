"""Values two programs must agree on, read from both sides' source. Change one side only and these fail."""
import re
from pathlib import Path

from nail_guard import HABITS

HERE = Path(__file__).resolve().parent
STORE = (HERE / "app/Shared/GuardSettings.swift").read_text() + (HERE / "app/Sources/Store.swift").read_text()
TODAY = (HERE / "app/Shared/Today.swift").read_text()  # the Habit list, shared with the widget
GUARD = (HERE / "nail_guard.py").read_text()


def test_the_iphone_and_the_mac_use_the_same_bluetooth_ids():
    ids = r'(SERVICE|VALUE) = CBUUID\(string: "([0-9A-F-]+)"\)'
    phone = dict(re.findall(ids, (HERE / "ble_link/ios/Sources/BLEWriter.swift").read_text()))
    mac = dict(re.findall(ids, (HERE / "ble_link/mac/main.swift").read_text()))
    assert phone.keys() == {"SERVICE", "VALUE"} and phone == mac


def test_pairing_and_the_receiver_hash_the_phone_the_same_way():
    body = r"func shortHash\(_ id: UUID\) -> String \{[^\n]*\n\s*(.+)\n"
    probe = re.search(body, (HERE / "hotkey/ble_probe.swift").read_text()).group(1).strip()
    receiver = re.search(body, (HERE / "ble_link/mac/main.swift").read_text()).group(1).strip()
    assert probe == receiver


def test_every_setting_the_app_writes_is_one_the_guard_reads_or_only_the_app_uses():
    block = re.search(r"struct GuardSettings: Codable, Equatable \{(.+?)\n\}", STORE, re.S).group(1)
    app_keys = set(re.findall(r"^\s*var (\w+)", block, re.M))
    guard_reads = set(re.findall(r'got\.get\("(\w+)"', GUARD))
    assert app_keys == guard_reads | {"cue", "hidden", "gray", "alsoScreen", "keys", "dim", "fitW", "fitH", "apps", "allowedApps",
                                      "camera", "pauseApps", "cueScreen", "theme", "accent", "cueColor", "glow", "cues"}  # cue look, menu list, gray screen, shortcuts: the app's own


def test_the_app_and_the_guard_name_the_same_habits():
    assert re.findall(r"case (\w+(?:, \w+)*)\n", TODAY)[0].split(", ") == list(HABITS)


def test_every_ui_line_the_guard_prints_is_one_the_app_handles():
    printed = set(re.findall(r'(?:ui|emit)\("(\w+)"', GUARD))
    handled = set(re.findall(r'case "(\w+)" where', STORE))
    assert printed and printed <= handled
    cue_words = set(re.findall(r'emit\("cue", self\.habit, "(\w+)"', GUARD))
    assert cue_words <= {"on", "hold", "run", "off"}  # Store.handle: on, hold|run, anything else = off


def test_the_cue_line_fills_in_the_time_the_guard_waits_before_each_sound():
    from nail_guard import CUE_WAIT, Rules
    cue = (HERE / "app/Sources/Cue.swift").read_text()
    m = re.search(r"let cueWait = ([\d.]+), phoneWait = ([\d.]+)", cue)
    assert m and (float(m.group(1)), float(m.group(2))) == (CUE_WAIT, Rules.PHONE_WAIT)


def test_until_tomorrow_ends_at_the_next_6_am_even_after_midnight(tmp_path):
    # Audit 12-13: pressed at 00:30 it ended at 06:00 the day after, about 30 h later.
    import subprocess
    check = tmp_path / "main.swift"
    check.write_text('''import Foundation
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
func at(_ d: Int, _ h: Int, _ m: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
precondition(nextMorning(after: at(14, 0, 30), calendar: cal) == at(14, 6, 0))
precondition(nextMorning(after: at(13, 23, 0), calendar: cal) == at(14, 6, 0))
precondition(nextMorning(after: at(14, 6, 0), calendar: cal) == at(15, 6, 0))
print("ok")
''')
    exe = tmp_path / "check"
    subprocess.run(["swiftc", "-o", str(exe), str(HERE / "app/Sources/Morning.swift"), str(check)],
                   check=True, capture_output=True, timeout=300)
    assert subprocess.run([str(exe)], capture_output=True, text=True, timeout=30).stdout == "ok\n"


def test_a_bluetooth_message_counts_only_signed_fresh_and_new(tmp_path):
    # Audit 12-14: the key went over the air in clear and a recorded message could be sent again.
    import subprocess
    check = tmp_path / "main.swift"
    check.write_text('''let key = "0123456789abcdef0123456789abcdef", now = 1_800_000_000.0, ms = Int(now * 1000)
func v(_ t: String, key k: String? = key, after: Double = 0) -> Verdict { check(t, key: k, now: now, after: after) }
let good = signedMessage("open", ms: ms, key: key)
precondition(v(good) == .ok(state: "open", ms: Double(ms)))
precondition(!good.contains(key))                                                // the key never travels
precondition(v(signedMessage("closed", ms: ms, key: "another key")) != .ok(state: "closed", ms: Double(ms)))
precondition(v("open|\\(ms)|\\(key)") != .ok(state: "open", ms: Double(ms)))      // yesterday's format: the key itself
precondition(v(good, key: nil) != .ok(state: "open", ms: Double(ms)))             // no key on this Mac yet
precondition(v(signedMessage("open", ms: ms, key: ""), key: "") != .ok(state: "open", ms: Double(ms)))  // an emptied key file
precondition(v(good, after: Double(ms)) != .ok(state: "open", ms: Double(ms)))    // the same message again
precondition(v(signedMessage("open", ms: ms - 61_000, key: key)) != .ok(state: "open", ms: Double(ms - 61_000)))
precondition(v(signedMessage("open", ms: ms + 61_000, key: key)) != .ok(state: "open", ms: Double(ms + 61_000)))
precondition(v(signedMessage("locked", ms: ms, key: key)) != .ok(state: "locked", ms: Double(ms)))
precondition(v("open|\\(ms)") != .ok(state: "open", ms: Double(ms)))
print("ok")
''')
    exe = tmp_path / "check"
    subprocess.run(["swiftc", "-o", str(exe), str(HERE / "ble_link/BLEMessage.swift"), str(check)],
                   check=True, capture_output=True, timeout=300)
    assert subprocess.run([str(exe)], capture_output=True, text=True, timeout=30).stdout == "ok\n"
