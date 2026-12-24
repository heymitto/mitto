from pathlib import Path
import pytest
from nail_guard import DEFAULT_MARGIN as MARGIN, BiteTracker, nearest_tip, finger_in_zone, mouth_zone, FACE_LEFT, FACE_RIGHT


def face_with_mouth(cx, cy, mouth_w=40, face_w=200):
    pts = [(0.0, 0.0)] * 478
    pts[61], pts[291] = (cx - mouth_w / 2, cy), (cx + mouth_w / 2, cy)
    pts[0], pts[17], pts[13], pts[14] = (cx, cy - 10), (cx, cy + 10), (cx, cy - 2), (cx, cy + 2)
    pts[FACE_LEFT], pts[FACE_RIGHT] = (cx - face_w / 2, cy - 60), (cx + face_w / 2, cy - 60)
    return pts


def hand_with_tip(x, y, tip=8):
    pts = [(900.0, 900.0)] * 21
    pts[tip] = (x, y)
    return pts


def test_tip_on_lips_is_a_hit():
    zone = mouth_zone(face_with_mouth(300, 300), margin=MARGIN)
    # Measured 12-08 (labeled session): bites sit at the lower lip, about 0.10 face widths below the
    # mouth centre (here 20 px), and up to 0.07 face widths outside the lips.
    assert finger_in_zone(zone, [hand_with_tip(305, 320)])
    assert finger_in_zone(zone, [hand_with_tip(300, 316, tip=4)])  # thumb
    assert finger_in_zone(zone, [hand_with_tip(300, 323)])  # 13 px under the lower lip
    assert finger_in_zone(zone, [hand_with_tip(333, 318)])  # 13 px past the lip corner


def test_tip_on_cheek_or_chin_is_not():
    zone = mouth_zone(face_with_mouth(300, 300), margin=MARGIN)
    assert not finger_in_zone(zone, [hand_with_tip(380, 300)])  # cheek
    assert not finger_in_zone(zone, [hand_with_tip(350, 300)])  # cheek, well past the lip corner
    assert not finger_in_zone(zone, [hand_with_tip(300, 276)])  # scratching the nose, above the upper lip
    # Measured 12-08: while scratching the nose, the nearest fingertip sat at the mouth centre or above.
    assert not finger_in_zone(zone, [hand_with_tip(300, 300)])
    assert not finger_in_zone(zone, [hand_with_tip(296, 303)])  # 0.015 face widths below the centre
    # 12-13: the box was lowered to 0.02 (biting the little finger sat just above 0.06); 0.045 now counts.
    assert finger_in_zone(zone, [hand_with_tip(296, 309)])
    assert not finger_in_zone(zone, [hand_with_tip(300, 360)])  # chin rest
    assert not finger_in_zone(zone, [])


def test_hand_resting_on_cheek_is_not():
    zone = mouth_zone(face_with_mouth(300, 300), margin=MARGIN)
    # Palm on the cheek, fingers up toward the eye: the lowest joint rests by the lip corner.
    resting = [(900.0, 900.0)] * 21
    resting[18], resting[19], resting[20] = (316, 330), (321, 318), (325, 268)  # pinky: joint at lip corner, tip up
    resting[14], resting[16] = (345, 290), (352, 225)
    assert not finger_in_zone(zone, [resting])


def test_short_touch_does_not_alert_held_touch_does():
    t = BiteTracker(hold=0.5, release=0.6, repeat=2.0)
    assert not t.update(True, 0.0)
    assert not t.update(True, 0.3)
    assert not t.update(False, 1.0)  # gone 0.7 s: reset, no bite
    assert t.bites == []
    assert not t.update(True, 2.0)
    assert t.update(True, 2.5)       # held 0.5 s: alert
    assert not t.update(True, 3.0)
    assert t.update(True, 4.5)       # still biting 2 s later: alert again
    assert not t.update(False, 5.2)  # hand gone 0.7 s: bite closed
    assert len(t.bites) == 1 and abs(t.bites[0][1] - 2.5) < 1e-9


def test_one_frame_dropout_keeps_one_bite():
    t = BiteTracker(hold=0.5, release=0.6, repeat=2.0)
    for now in (0.0, 0.25, 0.5):
        t.update(True, now)
    t.update(False, 0.75)            # one frame with no hand found
    t.update(True, 1.0)
    t.close()
    assert len(t.bites) == 1


def test_pause_mid_bite_closes_it_and_forgets_the_hand():
    t = BiteTracker(hold=0.5, release=0.6, repeat=2.0)
    t.update(True, 0.0)
    assert t.update(True, 0.5)
    t.close()                       # pause pressed while biting
    assert len(t.bites) == 1
    assert not t.update(True, 60.0)  # resumed a minute later: a new touch must be held again
    assert t.update(True, 60.5)


def test_nearest_tip_reports_how_far_and_which_way():
    face = face_with_mouth(300, 300)          # face width 200; zone y 312..330 (centre +12 px to lips +20 px)
    zone = mouth_zone(face, margin=MARGIN)
    gap, dx, dy, tip = nearest_tip(zone, [hand_with_tip(300, 350)], 200)
    assert (round(gap, 3), dx, round(dy, 3), tip) == (0.1, 0.0, 0.1, 8)   # 20 px under the zone
    assert nearest_tip(zone, [hand_with_tip(300, 315)], 200)[0] == 0.0
    assert nearest_tip(zone, [], 200) is None


def test_posture_upright_is_fine_slumped_or_leaning_in_is_not():
    from nail_guard import is_slouching
    base = {"y": 200.0, "w": 160.0}                 # eyes at y=200 px, face 160 px wide when sitting straight
    assert not is_slouching(205.0, 165.0, base)      # small shifts while sitting straight
    assert not is_slouching(180.0, 160.0, base)      # sitting taller is fine
    assert is_slouching(245.0, 160.0, base)          # head sank 45 px (> a quarter of the face width)
    assert is_slouching(200.0, 190.0, base)          # face 19% bigger: leaning in toward the screen


def test_a_cup_at_the_mouth_is_a_drink_not_a_bite():
    from nail_guard import drink_at_mouth
    zone = mouth_zone(face_with_mouth(300, 300), margin=MARGIN)   # face width 200
    assert drink_at_mouth(zone, 200, [(270, 290, 350, 420)])      # mug held to the lips
    assert drink_at_mouth(zone, 200, [(250, 330, 330, 440)])      # mug just under the lips, mid-sip
    assert not drink_at_mouth(zone, 200, [(500, 400, 580, 480)])  # mug on the desk to the side
    assert not drink_at_mouth(zone, 200, [(270, 520, 350, 620)])  # mug held low, chest height
    assert not drink_at_mouth(zone, 200, [])


def test_phone_is_head_down_and_eyes_down_against_your_own_screen_posture():
    # Numbers from the 12-08 phone session: face ~114 px wide; at the screen eyes ~220 px.
    from nail_guard import PhoneWatch
    w = PhoneWatch()
    assert not w.looking_at_phone(270, 114, 0.6)       # no baseline yet: never guesses
    for _ in range(40):
        w.looking_at_phone(220, 114, 0.15)              # looking at the screen builds the baseline
    assert w.looking_at_phone(262, 114, 0.45)           # phone: head down 0.37 face widths, eyes down
    assert not w.looking_at_phone(237, 114, 0.40)       # keyboard glance: head down 0.15 only
    assert not w.looking_at_phone(262, 114, 0.10)       # head low but eyes on the screen (slouching)
    assert not w.looking_at_phone(221, 114, 0.60)       # eyes down, head up (reading low on the screen)


def test_phone_time_never_moves_the_baseline():
    from nail_guard import PhoneWatch
    w = PhoneWatch()
    for _ in range(40):
        w.looking_at_phone(220, 114, 0.15)
    for _ in range(500):
        w.looking_at_phone(265, 114, 0.6)               # a long phone session
    assert w.looking_at_phone(265, 114, 0.6)            # still caught: eyes-down frames are not the baseline


def test_camera_off_reason_comes_from_the_first_true_probe_and_is_asked_at_most_every_2_s():
    from mac import OffCheck
    calls, state, now = [], {"asleep": False, "locked": False}, [0.0]
    probes = (("screen asleep", lambda: calls.append(1) or state["asleep"]),
              ("screen locked", lambda: state["locked"]))
    off = OffCheck(every=2.0, probes=probes, clock=lambda: now[0])
    assert off() is None
    state["locked"] = True
    now[0] = 1.0
    assert off() is None and len(calls) == 1      # 1 s later: the cached answer, macOS not asked again
    now[0] = 2.0
    assert off() == "screen locked"
    state["asleep"] = True
    now[0] = 4.0
    assert off() == "screen asleep"
    state["asleep"] = state["locked"] = False
    now[0] = 6.0
    assert off() is None                           # screen back: camera back on


def test_no_sound_while_the_microphone_is_in_use(monkeypatch):
    import mac
    import nail_guard
    played = []
    monkeypatch.setattr(nail_guard.subprocess, "Popen", lambda *a, **k: played.append(a))
    monkeypatch.setattr(mac, "mic_in_use", lambda: True)
    nail_guard.alert("/System/Library/Sounds/Funk.aiff")
    assert played == []
    monkeypatch.setattr(mac, "mic_in_use", lambda: False)
    nail_guard.alert("/System/Library/Sounds/Funk.aiff")
    assert len(played) == 1


def test_a_habits_next_sound_stops_its_last_one_and_each_plays_at_most_3_s(monkeypatch):
    import mac
    import nail_guard

    class Play:
        def __init__(self, args, **k):
            self.args, self.stopped = args, False
            started.append(self)
        def poll(self):
            return None  # still playing
        def terminate(self):
            self.stopped = True
    started = []
    monkeypatch.setattr(nail_guard, "PLAYING", {})
    monkeypatch.setattr(nail_guard.subprocess, "Popen", Play)
    monkeypatch.setattr(mac, "mic_in_use", lambda: False)
    nail_guard.alert("/tmp/long.mp3", "fingers")
    nail_guard.alert("/tmp/long.mp3", "nose")
    nail_guard.alert("/tmp/long.mp3", "fingers")
    assert [p.stopped for p in started] == [True, False, False]  # fingers' first stopped; nose plays on
    assert started[0].args[:3] == ["afplay", "-t", "3"]


def test_a_web_page_cannot_reach_the_iphone_link_or_read_its_key(tmp_path, monkeypatch):
    """Audit 12-23: a page in a browser on this Mac reaches 127.0.0.1:8765, the address the link trusts most."""
    import urllib.error, urllib.request
    import iphone
    from iphone import PhoneLink, from_a_web_page
    monkeypatch.setattr(iphone, "KEY_FILE", tmp_path / "ble_key")
    ours = [{"Host": "nailguard.local:8765"}, {"Host": "127.0.0.1:8765"}, {"Host": "192.168.1.20:8765"},
            {"Host": "localhost:8765"}, {"Host": "Someones-Mac.local"}, {"Host": "[::1]:8765"}, {}]
    assert not any(from_a_web_page(h) for h in ours)
    pages = [{"Host": "127.0.0.1:8765", "Sec-Fetch-Site": "cross-site"}, {"Host": "127.0.0.1:8765", "Origin": "https://evil.example"},
             {"Host": "127.0.0.1:8765", "Referer": "https://evil.example/"}, {"Host": "evil.example:8765"},
             {"Host": "nailguard.local.evil.example:8765"}, {"Host": "localhost.evil.example"}]
    assert all(from_a_web_page(h) for h in pages)
    link = PhoneLink()
    server = link.serve(port=0)  # the real listener, on a free port
    try:
        url = f"http://127.0.0.1:{server.server_address[1]}/phone?state=open"
        with pytest.raises(urllib.error.HTTPError) as refused:
            urllib.request.urlopen(urllib.request.Request(url, headers={"Sec-Fetch-Site": "cross-site"}), timeout=5)
        assert refused.value.code == 403 and not link.open_now()
        assert urllib.request.urlopen(url, timeout=5).read() == b"ok\n" and link.open_now()
    finally:
        server.shutdown()
        server.server_close()


def test_iphone_link_counts_open_until_closed_or_20_min_and_refuses_outside_the_home_network():
    from iphone import STALE, PhoneLink
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    assert link.handle("state=open", client="8.8.8.8") == 403 and not link.open_now()  # not from your Wi-Fi
    assert link.handle("state=maybe") == 400
    assert link.handle("state=open&app=Instagram", client="192.168.1.50") == 200 and link.open_now()
    now[0] += 60
    assert link.open_now()
    assert link.handle("key=old1&state=closed", client="10.0.0.7") == 200 and not link.open_now()  # old shortcuts still work
    link.handle("state=open")
    now[0] += STALE + 1
    assert not link.open_now()                     # the close never came: stop after 20 min


def test_only_the_iphone_rings_the_phone_sound_and_typing_or_an_empty_desk_never_does():
    from nail_guard import BiteTracker, phone_alert

    def first_beep(iphone, at_desk, idle, seconds=10):
        phone = BiteTracker(3.0, 1.5, 1.0)
        beeps = [t / 10 for t in range(seconds * 10 + 1) if phone_alert(iphone, at_desk, idle, t / 10, phone)]
        return beeps[0] if beeps else None

    assert first_beep(iphone=True, at_desk=True, idle=99) == 3.0
    assert first_beep(iphone=False, at_desk=True, idle=99) is None  # looking down, writing, reading
    assert first_beep(iphone=True, at_desk=True, idle=0) is None  # hands on the Mac
    assert first_beep(iphone=True, at_desk=False, idle=99) is None  # away from the desk


def test_the_phone_wait_is_a_setting_and_1_s_beeps_1_s_after_the_hands_leave_the_mac():
    # 2026-12-11: "the beeping starts like 3s into the bad habit ... let the user choose ... for me its 1s".
    from nail_guard import BiteTracker, phone_alert, parser
    a = parser().parse_args(["--phone-hold", "1", "--phone-hands-off", "1"])
    phone = BiteTracker(a.phone_hold, 1.5, 1.0)
    # an app is open; the last Mac input was at t=0 (idle grows with time)
    beeps = [t / 10 for t in range(51) if phone_alert(True, True, t / 10, t / 10, phone, a.phone_hands_off)]
    assert beeps[0] == 2.0                          # hands off 1 s, then 1 s on the phone
    phone = BiteTracker(a.phone_hold, 1.5, 1.0)     # hands already off when the app opens at t=0
    beeps = [t / 10 for t in range(51) if phone_alert(True, True, 30 + t / 10, t / 10, phone, a.phone_hands_off)]
    assert beeps[0] == 1.0
    assert parser().parse_args([]).phone_hold == 3.0  # the default for everyone else is unchanged


def test_or_s_phone_timing_beeps_the_moment_the_app_opens_and_never_after_it_closes():
    # 2026-12-11 11:30: "if i use my phone, i would like it to beep immediately, when i leave it, i dont want
    # it to keep beeping". run.sh gives Or hold 0: hands off the Mac 1 s, then the open itself beeps.
    import re
    from nail_guard import BiteTracker, phone_alert, parser
    timing = re.search(r"PHONE_TIMING=\((.*)\)", (Path(__file__).parent / "run.sh").read_text()).group(1).split()
    a = parser().parse_args(timing)
    phone = BiteTracker(a.phone_hold, 1.5, 1.0)
    # hands already off; the app opens at t=0 and closes (or the phone locks) at t=3.05
    beeps = [t / 100 for t in range(800) if phone_alert(t < 305, True, 30 + t / 100, t / 100, phone, a.phone_hands_off)]
    assert beeps[0] == 0.0
    assert max(beeps) < 3.05


def test_the_guard_stops_when_its_launcher_is_gone(monkeypatch):
    # The Swift helper starts the guard as its child (12-09: the AppleScript wrapper kept the Mac awake).
    # If the helper dies, the guard is handed to launchd (parent 1) and must stop, or the restarted helper
    # starts a second guard beside it.
    import os
    from nail_guard import orphaned
    monkeypatch.setattr(os, "getppid", lambda: 1)
    assert orphaned()
    monkeypatch.setattr(os, "getppid", lambda: 4321)
    assert not orphaned()


def test_power_check_reads_battery_current_and_claims_only_past_the_spread():
    from power_check import cpu_seconds, verdict, watts
    assert watts(2**64 - 1000, 12000) == 12.0  # 1 A drawn at 12 V; macOS reports -1000 mA as unsigned
    assert watts(500, 12000) == -6.0  # charging
    assert cpu_seconds("1:23.50") == 83.5 and cpu_seconds("1:02:03.00") == 3723.0
    assert verdict([8.0, 8.1, 8.2], [6.0, 6.1, 6.2])[1]
    assert not verdict([8.0, 7.0, 9.0], [7.8, 8.2, 7.5])[1]


def test_a_hand_far_from_the_mouth_is_no_hit_whatever_the_launcher():
    # 12-09: a botched break-test undo made finger_in_zone end in "return os.getppid() == 1"; every test passed
    # because the parent is never 1 under pytest. This pins the miss case with the parent forced to 1.
    import os
    from unittest import mock
    with mock.patch.object(os, "getppid", lambda: 1):
        assert not finger_in_zone((0, 0, 10, 10), [hand_with_tip(500, 500)])


def test_an_app_switch_keeps_the_phone_open_whatever_order_ios_sends():
    # Instagram -> TikTok: iOS may send "TikTok open" before "Instagram closed". Last-message-wins said closed.
    from iphone import STALE, PhoneLink
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    for q in ("open", "open", "closed"):
        link.handle(f"state={q}")
    assert link.open_now()                          # TikTok still open
    link.handle("state=closed")
    assert not link.open_now()
    for q in ("open", "closed", "open"):            # the other order
        link.handle(f"state={q}")
    assert link.open_now()
    link.handle("state=closed")
    assert not link.open_now()
    link.handle("state=closed")               # a close with nothing open stays at zero
    link.handle("state=open")
    assert link.open_now()
    for _ in range(5):                              # a burst of opens counts as at most two
        link.handle("state=open")
    link.handle("state=closed")
    link.handle("state=closed")
    assert not link.open_now()
    link.handle("state=open")
    now[0] += STALE + 1
    assert not link.open_now()


def test_the_iphone_state_starts_closed_when_the_camera_comes_back():
    # A "closed" sent while the Mac slept never arrived: the old "open" must not beep at you when you return.
    from iphone import PhoneLink
    link = PhoneLink()
    link.handle("state=open")
    link.reset()
    assert not link.open_now()


def test_a_fresh_open_survives_the_camera_coming_back_and_an_old_one_does_not():
    # Mark 2026-12-11-111608-missed: "open" 11:11:33 while the screen slept, camera back 11:12, the reset threw
    # it away, then 35 s on the phone with no beep. Only an open older than 5 min is a leftover from sleep.
    from iphone import PhoneLink
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    link.handle("state=open")
    now[0] += 30
    link.reset(older_than=300)
    assert link.open_now()
    now[0] += 300
    link.reset(older_than=300)
    assert not link.open_now()


def test_a_locked_iphone_ends_the_phone_state_and_holds_it_shut_while_heard(capsys):
    # 12-11 09:01: "open" with no "closed" (locked inside the app) beeped while he read the Mac.
    # The Mac hears the iPhone's own Bluetooth status: screen off ends the open at once, and a late "open"
    # (a slow automation) cannot reopen it while the screen is still off.
    from iphone import LOCK_FRESH, PhoneLink
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    link.handle("state=open")
    assert link.handle("state=locked&source=ble") == 200 and not link.open_now()
    link.handle("state=open&source=ble")
    assert not link.open_now()                                   # late open while locked: ignored
    link.handle("state=unlocked&source=ble")
    link.handle("state=open")
    assert link.open_now()                                       # unlocked and an app opened: beeps again
    link.handle("state=locked&source=ble")
    link.handle("state=locked&source=ble")                       # repeats keep it fresh, log once
    now[0] += LOCK_FRESH + 1
    link.handle("state=open")
    assert link.open_now()                                       # Bluetooth went quiet (phone left): shortcut only
    out = capsys.readouterr().out
    assert out.count("iPhone: locked") == 2


def test_unlocking_back_into_an_open_app_counts_as_open_again():
    # Timing test 12-11 11:33: WhatsApp open, phone locked, unlocked again: iOS returned to WhatsApp and sent no
    # new "open", so round 2 never beeped. The app in front at the lock is in front again at the unlock.
    from iphone import PhoneLink
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    link.handle("state=open")
    link.handle("state=locked&source=ble")
    assert not link.open_now()
    now[0] += 120
    link.handle("state=unlocked&source=ble")
    assert link.open_now()
    link.handle("state=closed")                                   # home screen: ends as usual
    link.handle("state=locked&source=ble")
    link.handle("state=unlocked&source=ble")
    assert not link.open_now()                                    # locked from the home screen: stays closed


def test_the_app_in_front_is_remembered_even_after_mac_use_ended_the_open():
    # 12-11 11:36: WhatsApp open, his hands touched the Mac (open ended), he locked, then the unlock landed straight
    # in WhatsApp ("i didnt entered whatsapp"): no "open" came and nothing beeped. Mac use or the camera coming back
    # ends the sound, but WhatsApp is still in front on the phone until iOS says "closed".
    from iphone import PhoneLink
    link = PhoneLink()
    link.handle("state=open")
    link.reset()                                                  # Mac use ended it
    link.handle("state=locked&source=ble")
    link.handle("state=unlocked&source=ble")
    assert link.open_now()
    from iphone import FRONT_FOR
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    link.handle("state=open")
    link.handle("state=locked&source=ble")
    now[0] += FRONT_FOR + 1                                       # a "closed" may have been lost long ago
    link.handle("state=unlocked&source=ble")
    assert not link.open_now()


def test_the_phone_mode_is_a_choice_apps_or_any_unlocked_screen():
    # 12-11: "your suggestion is solid but wont fit for everyone, we want options available".
    # apps (default): a chosen app open. unlocked: any unlocked screen, Bluetooth only, no app list.
    from iphone import LOCK_FRESH, PhoneLink
    from nail_guard import parser
    assert parser().parse_args([]).phone_mode == "apps"
    assert parser().parse_args(["--phone-mode", "unlocked"]).phone_mode == "unlocked"
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    assert not link.using(mode="unlocked")                        # never heard: no beep
    link.handle("state=unlocked&source=ble")
    assert link.using(mode="unlocked") and not link.using(mode="apps")
    link.handle("state=open")
    assert link.using(mode="apps")
    now[0] += LOCK_FRESH + 1
    assert not link.using(mode="unlocked")                        # Bluetooth quiet (phone left with you): no beep
    link.handle("state=locked&source=ble")
    assert not link.using(mode="unlocked") and not link.using(mode="apps")


def test_only_this_mac_can_say_the_iphone_is_locked():
    # Someone on the Wi-Fi must not be able to silence the phone sound.
    from iphone import PhoneLink
    link = PhoneLink()
    link.handle("state=open", client="192.168.1.50")
    assert link.handle("state=locked&source=ble", client="192.168.1.50") == 403 and link.open_now()


def test_the_pairing_picks_the_phone_that_follows_lock_and_unlock_not_the_strongest():
    from ble_pair import pick_phone
    marks = [("unlock", 0, 10), ("lock", 10, 20), ("unlock", 20, 30), ("lock", 30, 40)]
    rows = []
    for t in range(40):
        on = (t // 10) % 2 == 0
        rows.append({"t": t + 0.5, "device": "mine", "rssi": "-60", "type": "10", "status": "75" if on else "3d"})
        rows.append({"t": t + 0.5, "device": "near", "rssi": "-40", "type": "10", "status": "75"})  # always on
    assert pick_phone(rows, marks) == "mine"
    assert pick_phone([r for r in rows if r["device"] == "near"], marks) is None


def test_the_phone_sound_holds_the_face_60_s_only_while_an_app_is_open():
    # Phone in the lap, sitting close: the face was found in 34% of frames (session 12-08).
    from nail_guard import at_desk
    assert at_desk(face_now=True, last_face=0, iphone_open=False, now=100)
    assert at_desk(face_now=False, last_face=90, iphone_open=True, now=100)       # lost 10 s ago
    assert not at_desk(face_now=False, last_face=10, iphone_open=True, now=100)   # lost 90 s ago: you left
    assert not at_desk(face_now=False, last_face=99, iphone_open=False, now=100)  # no app open: as before


def test_the_log_never_gets_the_app_name(capsys):
    from iphone import PhoneLink
    PhoneLink().handle("state=open&app=Instagram")
    out = capsys.readouterr().out
    assert "iPhone: app open" in out and "Instagram" not in out


def test_the_shortcuts_are_the_same_for_everyone_so_one_icloud_link_serves_all():
    import plistlib
    from iphone import NAME, PORT, shortcut
    on = plistlib.loads(shortcut("open"))
    url = on["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["WFURL"]
    assert url == f"http://{NAME}.local:{PORT}/phone?state=open"
    assert "state=closed" in plistlib.loads(shortcut("closed"))["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["WFURL"]
    assert shortcut("open") == shortcut("open")    # no Mac name, no key: identical on every Mac


def test_each_shortcut_carries_its_own_ios27_app_automation():
    import plistlib
    from iphone import shortcut
    for state, want in (("open", "opened"), ("closed", "closed")):
        (trig,) = plistlib.loads(shortcut(state))["WFWorkflowTriggers"]
        assert trig["WFTriggerIdentifier"] == "WFAppInFocusTrigger"
        p = trig["WFTriggerSerializedParameters"]
        assert p["WFAppState"] == want
        assert p["WFSelectedApps"] == []   # nothing chosen for you: you pick the apps (Or 12-15)
    on, off = (plistlib.loads(shortcut(x))["WFWorkflowTriggers"][0]["WFTriggerUUID"] for x in ("open", "closed"))
    assert on != off


def test_the_allowed_pair_carries_your_apps_and_its_own_state():
    import plistlib
    from iphone import TRIGGER_IDS, shortcut
    mine = [("com.apple.Maps", "Maps"), ("com.waze.iphone", "Waze")]
    for state, want in (("allowed_open", "opened"), ("allowed_closed", "closed")):
        w = plistlib.loads(shortcut(state, mine))
        (trig,) = w["WFWorkflowTriggers"]
        p = trig["WFTriggerSerializedParameters"]
        assert p["WFAppState"] == want
        assert [(a["BundleIdentifier"], a["Name"]) for a in p["WFSelectedApps"]] == mine
        assert w["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["WFURL"].endswith(f"state={state}")
    assert len(set(TRIGGER_IDS.values())) == 4   # a second import replaces its own automation, never another


def test_setup_works_without_the_allowed_links_and_shows_them_when_present(tmp_path):
    import json
    from iphone import Setup, load_links
    f = tmp_path / "links.json"
    two = {"open": "https://www.icloud.com/shortcuts/aaa", "closed": "https://www.icloud.com/shortcuts/bbb"}
    f.write_text(json.dumps(two))
    s = Setup(load_links(f), log=None)
    assert "qr-allowed_open.png" not in s.page()
    f.write_text(json.dumps({**two, "allowed_open": "https://www.icloud.com/shortcuts/ccc",
                             "allowed_closed": "https://www.icloud.com/shortcuts/ddd"}))
    s = Setup(load_links(f), log=None)
    assert "qr-allowed_open.png" in s.page() and s.route(f"/{s.token}/qr-allowed_closed.png")[0] == 200
    assert s.route(f"/{s.token}/qr-nothing.png")[0] == 404


def test_allowed_app_lines_are_heard_by_setup(tmp_path):
    from iphone import PhoneLink, Setup
    log = tmp_path / "log"; log.write_text("")
    s = Setup({"open": "x", "closed": "y"}, log=log)
    link = PhoneLink(clock=lambda: 100.0)
    import contextlib, io
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        assert link.handle("state=allowed_open") == 200
    log.write_text(out.getvalue())
    assert out.getvalue().startswith("iPhone: allowed app open ")
    assert s.heard()["allowed_open"] is not None and s.heard()["open"] is None


def test_the_mac_announces_the_fixed_name_at_its_current_address():
    from iphone import NAME, PORT, announce_command
    cmd = announce_command("192.168.1.103")
    assert cmd[:2] == ["dns-sd", "-P"] and f"{NAME}.local" in cmd and "192.168.1.103" in cmd and str(PORT) in cmd


def test_setup_shows_one_qr_per_icloud_link_and_no_phone_page(tmp_path):
    import json
    from iphone import Setup, load_links
    with __import__("pytest").raises(SystemExit):
        load_links(tmp_path / "missing.json")      # never a half setup: say what to do
    f = tmp_path / "links.json"
    f.write_text(json.dumps({"open": "https://www.icloud.com/shortcuts/aaa", "closed": "https://www.icloud.com/shortcuts/bbb"}))
    links = load_links(f)
    s = Setup(links, log=None)
    assert s.route(f"/{s.token}/")[0] == 200
    assert s.route(f"/{s.token}/phone")[0] == 404  # the iPhone never sees a page of ours
    assert s.route("/wrongtoken/")[0] == 404
    assert "qr-open.png" in s.page() and "qr-closed.png" in s.page()


def test_setup_reports_what_the_mac_heard_since_it_started(tmp_path):
    from iphone import Setup
    log = tmp_path / "log"
    log.write_text("iPhone: app open 09:00:00.\n")   # before setup: not counted
    s = Setup({"open": "x", "closed": "y"}, log=log)
    assert set(s.heard().values()) == {None}
    with log.open("a") as f:
        f.write("Check: face found.\niPhone: app open 12:01:02.\niPhone: app closed 12:01:09.\n")
    assert s.heard() == {"open": "12:01:02", "closed": "12:01:09", "allowed_open": None, "allowed_closed": None}


def test_the_link_works_only_on_a_network_where_you_connected_your_iphone():
    # At a café or office the Mac must neither announce nailguard.local nor take a request.
    from iphone import PhoneLink, home_ip, router_id
    home = router_id("60:d8:a4:8e:e7:56")
    assert home != "60:d8:a4:8e:e7:56" and home == router_id("60:D8:A4:8E:E7:56")   # kept hashed, case-blind
    nets = [("10.8.0.2", None), ("192.168.1.103", home)]                              # a VPN first, then Wi-Fi
    assert home_ip(nets, {home}) == "192.168.1.103"
    assert home_ip(nets, set()) is None
    assert home_ip([("172.20.10.3", router_id("aa:bb:cc:dd:ee:ff"))], {home}) is None  # café
    link = PhoneLink()
    link.away = True
    assert link.handle("state=open", client="192.168.1.50") == 403 and not link.open_now()
    link.away = False
    assert link.handle("state=open", client="192.168.1.50") == 200


def test_away_from_home_the_link_still_takes_this_macs_bluetooth_helper():
    # Away from home the iPhone reaches the Mac over Bluetooth; the Mac's helper passes it on from 127.0.0.1.
    from iphone import PhoneLink
    link = PhoneLink()
    link.away = True
    assert link.handle("state=open&source=ble", client="127.0.0.1") == 200 and link.open_now()
    assert link.handle("state=closed", client="192.168.1.50") == 403


def test_a_leftover_announcer_from_a_killed_guard_is_stopped_first():
    from iphone import announce_command, stale_announcers
    ps = f"101 {' '.join(announce_command('192.168.1.103'))}\n202 dns-sd -P Other _x._tcp local 1 x.local 1.2.3.4\n"
    assert stale_announcers(ps) == [101]


def test_an_announcer_that_will_not_stop_is_killed_and_the_check_goes_on():
    import subprocess
    from iphone import Announce

    class Stuck:  # a dns-sd that ignores the polite stop
        killed = False
        def poll(self): return None
        def terminate(self): pass
        def kill(self): self.killed = True
        def wait(self, timeout=None):
            if not self.killed:
                raise subprocess.TimeoutExpired("dns-sd", timeout)
    a = Announce(link=None)
    a.proc = stuck = Stuck()
    a.stop_proc()                                  # must not raise: that would end the 30 s loop
    assert stuck.killed and a.proc is None


def test_the_network_is_recognised_without_location_permission():
    from iphone import network_id
    summary = "  BSSID : <redacted>\n        RouterAdvertisement : from fe80::62d8:a4ff:fe8e:e756, length 144\n  SSID : <redacted>\n"
    packet = ("server_identifier (ip): 192.168.1.1\nlease_time (uint32): 0x93a80\nsubnet_mask (ip): 255.255.255.0\n"
              "router (ip_mult): {192.168.1.1}\ndomain_name_server (ip_mult): {192.168.1.1}\ndomain_name (string): lan\n")
    home = network_id(summary, packet)
    assert home and home == network_id(summary, "")                      # the router's IPv6 address decides
    other = summary.replace("e756", "0001")
    assert network_id(other, packet) != home                              # another router
    no_v6 = network_id("", packet)
    assert no_v6 and no_v6 != home and no_v6 == network_id("", packet)    # no IPv6: the DHCP answer
    assert network_id("", packet.replace("0x93a80", "0x15180")) != no_v6
    assert network_id("", "") is None                                     # no router


def test_one_second_of_mac_input_ends_an_open_app_that_never_sent_closed():
    # 2026-12-10 12:36 and 2026-12-11 08:57: an "open" with no "closed" (phone locked inside the app) kept the
    # phone sound going while Or read the Mac. Moving the mouse or typing for 1 s means the phone is down;
    # 3 s of typing was too strict (scrolling never ended it). A single nudge does not count.
    from nail_guard import TypingEndsOpen
    rule = TypingEndsOpen()
    assert not rule.update(idle=0.2, now=0.0)
    assert not rule.update(idle=0.2, now=0.5)
    assert rule.update(idle=0.2, now=1.0)          # 1 s of input in a row
    rule = TypingEndsOpen()
    rule.update(idle=0.2, now=0.0)                 # one nudge
    assert not rule.update(idle=1.2, now=1.0)      # then nothing: never counts
    assert not rule.update(idle=0.1, now=4.0)
    assert not rule.update(idle=0.6, now=4.5)
    assert rule.update(idle=0.2, now=5.0)


def test_the_log_names_the_path_and_when_the_open_began_never_the_app(capsys):
    # 2026-12-11: "beeping for no reason" could not be traced: the log never said which sound played or
    # which path an "open" came by.
    from iphone import PhoneLink
    link = PhoneLink()
    link.handle("state=open&app=Instagram", client="192.168.1.20")
    first = link.opened_at()
    link.handle("state=open&source=ble", client="127.0.0.1")
    out = capsys.readouterr().out
    assert "Via wifi." in out and "Via ble." in out and "Instagram" not in out
    assert link.opened_at() == first               # a second open does not move the start


def run_cue(mix, hits, step=0.125, hold=0.5, repeat=1.0, release=0.6, cut=None, wait=3.0, once=False):
    """Frames of a fingertip at the mouth (1) or not (0) through a Cue; returns (events, sound times).
    cut: the frame at which the cue is closed from outside (as a camera drop does)."""
    from nail_guard import Cue
    events, sounds = [], []
    t = BiteTracker(hold, release=release, repeat=repeat)
    c = Cue("fingers", emit=lambda *w: events.append((round(now, 3),) + w))
    for i, hit in enumerate(hits):
        now = i * step
        if i == cut:
            c.off()
        if c.update(t.update(bool(hit), now), t, now, mix, wait, once):
            sounds.append(now)
    return events, sounds


PHONE = dict(hold=0.0, release=1.5, repeat=1.0)  # run.sh: --phone-hold 0, a 1 s key press = 1 s unseen


def test_one_key_press_mid_sound_does_not_silence_the_phone():
    _, sounds = run_cue("cue_sound", [1] * 40 + [0] * 8 + [1] * 80, **PHONE)  # phone 5 s, press 1 s, phone 10 s
    assert any(6.0 <= s <= 6.5 for s in sounds) and sounds[-1] >= 15.0


def test_a_key_press_during_the_first_cue_keeps_the_first_sound():
    _, sounds = run_cue("cue_sound", [1] * 16 + [0] * 8 + [1] * 80, **PHONE)  # press at 2 s
    assert sounds and sounds[0] <= 3.5 and sounds[-1] >= 12.0


def test_a_cue_closed_from_outside_comes_back_and_sounds_3_s_later():
    events, sounds = run_cue("cue_sound", [1] * 80, cut=40)  # closed at 5 s while the bite goes on
    ons = [e[0] for e in events if e[3] == "on"]
    assert len(ons) == 2 and ons[1] >= 5.0
    assert any(ons[1] + 3.0 <= s <= ons[1] + 3.25 for s in sounds)


def test_a_short_gap_across_the_3_s_mark_gives_one_beep_not_two():
    _, sounds = run_cue("cue_sound", [1] * 20 + [0] * 6 + [1] * 32)  # out 0.75 s from 2.5 s
    assert len([s for s in sounds if 3.0 <= s < 4.0]) == 1


def test_the_cue_shows_3_s_before_the_first_sound_then_the_repeats_follow():
    events, sounds = run_cue("cue_sound", [1] * 48)  # 6 s at the mouth, 8 frames a second
    assert events == [(0.5, "cue", "fingers", "on")]
    assert sounds[0] == 3.5 and sounds[1:] == [4.5, 5.5]


def test_a_bite_that_flickers_keeps_the_cue_and_never_sounds_while_the_hand_is_out():
    flicker = ([1] * 5 + [0] * 4) * 10  # 12-13 live: tip in the box 0.6 s, out 0.5 s, again and again
    events, sounds = run_cue("cue_sound", flicker + [0] * 16)
    words = [e[3] for e in events]
    assert events[0] == (0.5, "cue", "fingers", "on") and words[-1] == "off" and words.count("on") == 1
    assert "hold" in words and "run" in words  # the line stops while the hand is out and goes on after
    # the first sound: 3 s after the cue, on the first frame the hand is seen again (never while it is out)
    seen = [i * 0.125 for i, h in enumerate(flicker) if h]
    assert sounds and sounds[0] == min(t for t in seen if t >= 3.5)


def test_taking_the_finger_away_fades_the_cue_at_once_and_it_leaves_1_s_later():
    events, sounds = run_cue("cue_sound", [1] * 16 + [0] * 24)  # 2 s at the mouth, then hands down
    last_seen = 15 * 0.125
    assert sounds == []
    assert [e[1:3] + e[3:4] for e in events] == [("cue", "fingers", "on"), ("cue", "fingers", "hold"),
                                                ("cue", "fingers", "off")]
    assert events[1][0] == last_seen + 0.125 and events[2][0] == last_seen + 1.0


def test_cue_only_never_sounds_and_sound_only_keeps_todays_timing():
    events, sounds = run_cue("cue", [1] * 48)
    assert sounds == [] and events[0][1:] == ("cue", "fingers", "on")
    events, sounds = run_cue("sound", [1] * 48)
    assert events == [] and sounds[0] == 0.5


def test_the_posture_sound_comes_at_3_s_even_though_it_repeats_only_every_30_s():
    _, sounds = run_cue("cue_sound", [1] * 48, hold=0.0, repeat=30.0)
    assert sounds == [3.0]


def test_settings_from_the_app_win_over_run_sh_and_a_broken_file_is_ignored(tmp_path, capsys):
    from nail_guard import load_settings, parser
    args = parser().parse_args(["--phone-mode", "apps"])
    f = tmp_path / "settings.json"
    s = load_settings(f, args)
    assert s["mix"] == "sound" and all(s["habits"].values())  # no file: exactly today's behaviour
    f.write_text('{"habits": {"posture": false, "x": false}, "mix": "cue_sound", "phone_mode": "unlocked",'
                 ' "sounds": {"phone": "/System/Library/Sounds/Funk.aiff", "fingers": "/nope.aiff"}}')
    s = load_settings(f, args)
    assert s["habits"]["posture"] is False and "x" not in s["habits"]
    assert s["mix"] == "cue_sound" and s["phone_mode"] == "unlocked"
    assert s["sounds"]["phone"].endswith("Funk.aiff") and s["sounds"]["fingers"] == args.sound  # missing file kept out
    f.write_text("{broken")
    assert load_settings(f, args)["mix"] == "sound"
    assert "Settings not read" in capsys.readouterr().out


def test_a_settings_change_is_picked_up_while_running(tmp_path):
    import os
    from nail_guard import LiveSettings, parser
    f = tmp_path / "settings.json"
    live = LiveSettings(f, parser().parse_args([]))
    assert live.get(0.0)["mix"] == "sound"
    f.write_text('{"mix": "cue"}')
    os.utime(f, (1, 1))
    assert live.get(0.1)["mix"] == "sound"  # checked 5 times a second, not on every frame
    assert live.get(0.2)["mix"] == "cue"


def test_a_home_wifi_sender_gets_the_bluetooth_key_and_strangers_do_not(tmp_path, monkeypatch):
    # Audit 12-13: the Bluetooth receiver took messages from any device in range; now it needs this key.
    import urllib.error
    import urllib.request
    import iphone
    monkeypatch.setattr(iphone, "KEY_FILE", tmp_path / "ble_key")
    key = iphone.ble_key()
    assert len(key) == 32 and iphone.ble_key() == key and oct((tmp_path / "ble_key").stat().st_mode)[-3:] == "600"
    (tmp_path / "ble_key").write_text("")  # emptied: a new key, never an empty one that anyone could sign with
    assert len(iphone.ble_key()) == 32 and oct((tmp_path / "ble_key").stat().st_mode)[-3:] == "600"
    key = iphone.ble_key()
    link = iphone.PhoneLink()
    server = link.serve(port=0)
    port = server.server_address[1]
    try:
        url = f"http://127.0.0.1:{port}/phone?state=open"
        assert urllib.request.urlopen(url, timeout=5).read() == b"ok\n"   # this Mac's own helpers: no key needed
        link.away = True                                                   # refused: no answer, no key
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{port}/phone?state=nonsense", timeout=5)
        except urllib.error.HTTPError as e:
            assert e.code == 400 and key.encode() not in e.read()
    finally:
        server.shutdown()
    assert iphone.answer(200, "192.168.1.50", key) == f"ok {key}\n".encode()   # a home sender that was let in
    assert iphone.answer(403, "192.168.1.50", key) == b"no\n"
    assert iphone.answer(200, "192.168.1.50", key, True) == f"ok {key} sounded\n".encode()  # the iPhone redraws its widget


def test_a_fingertip_at_the_nostrils_is_the_nose_and_one_at_the_lip_is_not():
    from nail_guard import NOSTRILS, NOSE_NEAR, NOSE_SPLIT, nose_gap
    pts = face_with_mouth(300, 260)  # face 200 px wide
    pts[NOSTRILS[0]], pts[NOSTRILS[1]] = (290, 220), (310, 220)
    assert nose_gap(pts, [hand_with_tip(300, 222)]) < NOSE_NEAR
    assert nose_gap(pts, [hand_with_tip(300, 270)]) >= NOSE_SPLIT  # at the lower lip: a bite, 0.25 face widths away
    assert nose_gap(pts, []) == float("inf")


def test_the_nose_has_its_own_cue_and_sound_and_never_sounds_as_fingers():
    from nail_guard import Rules, parser
    events = []
    rules = Rules(parser().parse_args([]), emit=lambda *w: events.append(w))
    heard = [(i / 8, s) for i in range(40) for s in rules.step(i / 8, False, True, False, 10.0, False, "cue_sound", True)]
    assert heard and {s for _, s in heard} == {"nose"} and heard[0][0] >= 3.0
    assert ("cue", "nose", "on") in events


SESSION = Path(__file__).parent / "sessions" / "nose-2026-12-14.csv"


@pytest.mark.skipif(not SESSION.exists(), reason="Or's spoken nose session is not on this machine")
def test_the_spoken_session_bites_ring_fingers_and_picks_ring_nose():
    """Replays the 12-15 session (every finger, four angles, picks, scratches) through Rules with the live split."""
    import csv
    from nail_guard import NOSE_NEAR, NOSE_SPLIT, Rules, parser
    rules, heard, cur = Rules(parser().parse_args([]), emit=lambda *w: None), {}, None
    for r in csv.DictReader(open(SESSION)):
        gap = (float(r["rx"]) ** 2 + float(r["ry"]) ** 2) ** 0.5 if r.get("rx") else float("inf")
        hit = r.get("mouth_hit") == "1" and gap >= NOSE_SPLIT
        key = (r["label"], r["rep"])
        for s in rules.step(float(r["t"]), hit, True, False, 10.0, False, "sound", gap < NOSE_NEAR):
            heard.setdefault(key, set()).add(s)
    def count(label, habit):
        return sum(habit in v for (lab, _), v in heard.items() if lab == label)
    assert count("bite", "fingers") == 12 and count("bite", "nose") == 0
    assert count("pick", "nose") == 5 and count("pick", "fingers") <= 1
    assert count("scratch", "nose") == 0 and count("chin", "fingers") + count("cheek", "fingers") == 0


def test_sound_once_plays_one_sound_per_run_with_or_without_the_cue():
    assert run_cue("cue_sound", [1] * 64, once=True)[1] == [3.5]  # cue at 0.5 s (hold), sound 3 s later
    assert run_cue("cue_sound", [1] * 64)[1][:2] == [3.5, 4.5]  # keep sounding: the repeats go on
    assert len(run_cue("sound", [1] * 64, once=True)[1]) == 1


def test_a_run_that_keeps_beeping_is_flagged_first_once_and_a_silent_cue_never():
    """Or 12-18: "if it continues to beep for one intervention it counts as one; if it just loads and not beep it does
    not count". The app counts only the sounds the guard marks first."""
    from nail_guard import Cue

    def firsts(mix, hits, **kw):
        t, c, out = BiteTracker(0.5, release=0.6, repeat=1.0), Cue("fingers", emit=lambda *w: None), []
        for i, hit in enumerate(hits):
            if c.update(t.update(bool(hit), i * 0.125), t, i * 0.125, mix, **kw):
                out.append(c.first)
        return out

    six_s = firsts("cue_sound", [1] * 64)
    assert len(six_s) >= 4 and six_s.count(True) == 1 and six_s[0]
    assert firsts("cue_sound", [1] * 64 + [0] * 16 + [1] * 64).count(True) == 2  # hand away, then a new run
    assert firsts("cue_sound", [1] * 20 + [0] * 16) == []  # the cue showed, no sound: nothing to count
    assert firsts("sound", [1] * 64).count(True) == 1


def test_the_wait_before_the_sound_follows_the_setting():
    assert run_cue("cue_sound", [1] * 64, wait=1.0)[1][0] == 1.5
    assert run_cue("cue_sound", [1] * 64, wait=5.0)[1][0] == 5.5


def test_wait_and_repeat_are_read_from_settings_and_odd_values_ignored(tmp_path):
    from nail_guard import CUE_WAIT, load_settings, parser
    args, f = parser().parse_args([]), tmp_path / "settings.json"
    f.write_text('{"wait": 5, "once": true}')
    s = load_settings(f, args)
    assert s["wait"] == 5.0 and s["once"] is True
    f.write_text('{"wait": 7, "once": "yes"}')
    s = load_settings(f, args)
    assert s["wait"] == CUE_WAIT and s["once"] is False


def test_strict_counts_any_unlocked_screen_except_an_allowed_app():
    from iphone import STALE, PhoneLink
    now = [1000.0]
    link = PhoneLink(clock=lambda: now[0])
    link.handle("state=unlocked&source=ble")
    assert link.using("strict")
    link.handle("state=allowed_open")                      # Maps in front
    assert not link.using("strict") and link.using("unlocked")
    link.handle("state=allowed_closed")
    assert link.using("strict")
    link.handle("state=allowed_open")
    now[0] += STALE + 1
    link.handle("state=unlocked&source=ble")
    assert link.using("strict")                             # a lost "closed" never silences it for good


def test_your_hours_pick_the_phone_mode_and_the_rest_use_the_main_one(tmp_path):
    from datetime import datetime
    from nail_guard import load_settings, parser, phone_mode_now
    f = tmp_path / "settings.json"
    f.write_text('{"phone_mode": "apps", "phone_hours": ['
                 '{"days": "weekdays", "start": "09:00", "end": "18:00", "mode": "strict"},'
                 '{"days": "every", "start": "22:00", "end": "02:00", "mode": "unlocked"},'
                 '{"days": "every", "start": "9", "end": "10:00", "mode": "strict"},'
                 '{"days": "someday", "start": "09:00", "end": "10:00", "mode": "strict"}]}')
    s = load_settings(f, parser().parse_args([]))
    assert len(s["phone_hours"]) == 2                       # the broken ones are dropped
    at = lambda d, hm: phone_mode_now(s, datetime(2026, 12, d, *map(int, hm.split(":"))))  # 14 Dec 2026 = Monday
    assert at(14, "08:59") == "apps" and at(14, "09:00") == "strict" and at(14, "17:59") == "strict"
    assert at(14, "18:00") == "apps"                        # the end minute is outside
    assert at(19, "12:00") == "apps"                        # Saturday: weekdays only
    assert at(19, "23:30") == "unlocked" and at(20, "01:59") == "unlocked" and at(20, "02:00") == "apps"


def test_hours_past_midnight_belong_to_the_day_they_started():
    from datetime import datetime
    from nail_guard import phone_mode_now
    s = {"phone_mode": "apps", "phone_hours": [{"days": "weekdays", "start": "22:00", "end": "02:00", "mode": "strict"}]}
    at = lambda d, hm: phone_mode_now(s, datetime(2026, 12, d, *map(int, hm.split(":"))))
    assert at(19, "01:00") == "strict"   # Saturday 01:00: Friday night's hours
    assert at(14, "01:00") == "apps"     # Monday 01:00: Sunday night, not a weekday


def test_each_habit_page_has_its_own_values_and_the_old_shared_ones_still_apply(tmp_path):
    # 12-16, one page per habit: per-habit values win; a file from before keeps its shared wait (not the phone's).
    from nail_guard import CUE_WAIT, NOSE_NEAR, Rules, load_settings, parser
    args, f = parser().parse_args([]), tmp_path / "settings.json"
    f.write_text('{"mix": "cue_sound", "wait": 1}')
    s = load_settings(f, args)
    assert s["per"]["fingers"]["wait"] == 1.0 and s["per"]["phone"]["wait"] == Rules.PHONE_WAIT
    assert s["per"]["nose"]["mix"] == "cue_sound" and s["per"]["nose"]["near"] == NOSE_NEAR
    f.write_text('{"mix": "cue_sound", "camera_index": 1, "per": {"nose": {"mix": "cue", "wait": 5, "near": 0.06, "hold": 1},'
                 ' "posture": {"drop": 0.35, "hold": 30}, "phone": {"wait": 0, "hands_off": 5},'
                 ' "fingers": {"hold": 0.7, "wait": 2, "mix": "loud"}}}')
    s = load_settings(f, args)
    assert s["per"]["nose"] == {"mix": "cue", "wait": 5.0, "once": False, "hold": 1.0, "near": 0.06}
    assert s["per"]["posture"]["drop"] == 0.35 and s["per"]["posture"]["hold"] == 30.0
    assert s["per"]["phone"]["hands_off"] == 5.0 and s["camera"] == 1
    assert s["per"]["fingers"] == {"mix": "cue_sound", "wait": CUE_WAIT, "once": False, "hold": 0.5}  # odd values ignored


def test_one_habit_on_cue_only_stays_silent_while_another_sounds_after_its_own_wait():
    from nail_guard import HABITS, Rules, parser
    rules = Rules(parser().parse_args([]), emit=lambda *w: None)
    mix = {h: "cue_sound" for h in HABITS} | {"nose": "cue"}
    wait = {h: 3.0 for h in HABITS} | {"fingers": 1.0, "phone": 0.0}
    heard = [(i / 8, s) for i in range(40) for s in rules.step(i / 8, True, True, False, 10.0, False, mix, True, wait, False)]
    assert {s for _, s in heard} == {"fingers"} and heard[0][0] == 1.5  # held 0.5 s, then its own 1 s


def test_what_counts_moves_the_hold_and_the_hands_off_time():
    from nail_guard import Rules, parser
    rules = Rules(parser().parse_args([]), emit=lambda *w: None)
    per = {"fingers": {"hold": 2.0}, "nose": {"hold": 0.5}, "posture": {"hold": 10.0}, "phone": {"hands_off": 5.0}}
    rules.tune(per)
    one_second = [s for i in range(8) for s in rules.step(i / 8, True, True, False, 10.0, False, "sound")]
    assert one_second == [] and rules.hands_off == 5.0  # a 1 s touch is shorter than "Ignore touches shorter than 2 s"
    assert rules.step(2.0, True, True, False, 10.0, False, "sound") == ["fingers"]


def test_a_dark_frame_is_smoothed_and_a_bright_one_is_left_alone():
    import cv2
    import numpy as np
    from nail_guard import dark_room
    grain = np.random.default_rng(0).integers(0, 40, (48, 64, 3), dtype=np.uint8)
    assert dark_room(cv2, grain).std() < grain.std()
    bright = grain + 120
    assert dark_room(cv2, bright) is bright


def test_posture_save_and_staleness():
    from nail_guard import posture_base, posture_fits, MovedCheck
    still = [(200.0 + i % 3, 160.0) for i in range(30)]
    base = posture_base(still, 0, (640, 480))
    assert base["y"] == 201.0 and base["cam"] == 0 and base["size"] == [640, 480]
    assert posture_base(still + [(260.0, 160.0)] * 10, 0, (640, 480)) is None  # moved while saving
    assert posture_fits(base, 0, (640, 480)) is None
    assert posture_fits(base, 1, (640, 480)) == "camera" and posture_fits(base, 0, (1280, 720)) == "camera"
    assert posture_fits({"y": 1, "w": 1}, 3, (1, 1)) is None  # saved before cam/size existed
    m = MovedCheck()
    assert not any(m.update(True, t) for t in range(0, 299))
    assert m.update(True, 300)  # 5 minutes slouched without a break
    m = MovedCheck()
    for t in range(0, 200):
        m.update(True, t)
    for t in range(200, 206):
        m.update(False, t)  # 5 s straight: starts over
    assert not m.update(True, 400)
    m = MovedCheck()
    for t in range(0, 301):
        m.update(t % 50 != 0, t)  # one straight frame now and then is not a break
    assert m.update(True, 301)
    m = MovedCheck()
    for t in range(0, 250):
        m.update(True, t)
    assert not m.update(True, 1000)  # a pause in between: the old run does not count


def test_a_fingertip_on_the_cheek_is_face_but_not_at_the_mouth_nose_or_in_front():
    from nail_guard import NOSTRILS, face_touch
    M = MARGIN
    pts = [p if p != (0.0, 0.0) else (300.0, 240.0) for p in face_with_mouth(300, 260)]  # face 200 px wide
    pts[10], pts[152] = (300, 140), (300, 330)  # forehead, chin
    pts[NOSTRILS[0]], pts[NOSTRILS[1]] = (290, 220), (310, 220)
    zone = mouth_zone(pts, M)
    assert face_touch(pts, [hand_with_tip(220, 240)], zone)  # the cheek
    assert face_touch(pts, [hand_with_tip(300, 160)], zone)  # the forehead
    assert not face_touch(pts, [hand_with_tip(300, 270)], zone)  # the lower lip: Mouth's
    assert not face_touch(pts, [hand_with_tip(300, 222)], zone)  # the nostrils: Nose's
    assert not face_touch(pts, [hand_with_tip(450, 240)], zone)  # beside the face
    near = hand_with_tip(220, 240)
    near[0], near[9] = (300, 300), (300, 520)  # a hand 1.1 face widths long: held up near the camera
    assert not face_touch(pts, [near], zone)
    assert not face_touch(pts, [], zone)


def test_the_face_has_its_own_cue_and_waits_two_seconds():
    from nail_guard import Rules
    import argparse
    args = argparse.Namespace(hold=0.5, repeat=1.0, phone_hold=1.0, phone_repeat=1.0, posture_hold=10.0, phone_hands_off=1.0)
    rules = Rules(args, emit=lambda *a: None)
    heard = [(i / 8, s) for i in range(40) for s in rules.step(i / 8, False, True, False, 10.0, False, "sound", touch=True)]
    assert heard and {s for _, s in heard} == {"face"} and heard[0][0] >= 2.0
