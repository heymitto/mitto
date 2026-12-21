"""Replays every saved mark (marks/*.csv) through the current rules. See marks.py."""
from pathlib import Path

import pytest

from marks import MARKS, Ring, load, passes

FIXED = MARKS / "fixed.txt"  # one mark file name per line: fixed marks must pass from then on


def frames(seconds, fps=8, **row):
    """A run of identical frames, `seconds` long."""
    base = dict(face=True, in_zone=False, drink=False, idle=10.0, iphone_open=False, eye_y=160.0, face_w=120.0,
                looks_down=False, sounds="")
    base.update(row)
    return [base] * int(seconds * fps)


def record(tmp_path, kind, *runs, base=None):
    ring, t = Ring(), 0.0
    for run in runs:
        for r in run:
            ring.add(t, **r)
            t += 1 / 8
    return load(ring.save(kind, base, folder=tmp_path))


def test_a_wrong_finger_mark_fails_while_the_rule_still_beeps(tmp_path):
    kind, base, rows, _ = record(tmp_path, "wrong", frames(30), frames(3, in_zone=True, sounds="fingers"), frames(5))
    assert kind == "wrong" and len(rows) == 38 * 8 and rows[-1]["t"] == 0.0
    assert not passes(kind, rows, base)[0]          # today's rule beeps again: a known failure until fixed


def test_a_quiet_wrong_mark_passes_and_a_drink_is_quiet(tmp_path):
    kind, base, rows, _ = record(tmp_path, "wrong", frames(20), frames(3, in_zone=True, drink=True, sounds="fingers"))
    assert passes(kind, rows, base)[0]


def test_a_missed_mark_passes_only_when_some_sound_plays(tmp_path):
    kind, base, rows, _ = record(tmp_path, "missed", frames(40))
    assert not passes(kind, rows, base)[0]
    kind, base, rows, _ = record(tmp_path, "missed", frames(10), frames(6, iphone_open=True, idle=5.0))
    assert passes(kind, rows, base)[0]               # app open, hands off 5 s, face seen: phone sound


def test_a_mark_is_replayed_with_the_timing_it_ran_with(tmp_path):
    ring, t = Ring(), 0.0
    for r in frames(10) + frames(2.5, iphone_open=True, idle=30.0):
        ring.add(t, **r)
        t += 1 / 8
    path = ring.save("missed", None, folder=tmp_path, settings=["--phone-hold", "1", "--phone-hands-off", "1"])
    kind, base, rows, settings = load(path)
    assert passes(kind, rows, base, settings)[0]     # 1 s wait: the 2.5 s open beeps
    assert not passes(kind, rows, base)[0]           # default 3 s wait: it does not


def test_the_ring_keeps_60_seconds(tmp_path):
    kind, base, rows, _ = record(tmp_path, "missed", frames(90))
    assert -60.2 <= rows[0]["t"] <= -59.8


MARK_FILES = sorted(MARKS.glob("*.csv")) if MARKS.exists() else []


@pytest.mark.parametrize("path", MARK_FILES, ids=[p.name for p in MARK_FILES])
def test_saved_mark(path):
    kind, base, rows, settings = load(path)
    ok, why = passes(kind, rows, base, settings)
    fixed = FIXED.exists() and path.name in FIXED.read_text().split()
    if not ok and not fixed:
        pytest.xfail(f"not fixed yet: {why}")
    assert ok, why


def test_a_mark_keeps_the_hand_shape_and_old_marks_still_load(tmp_path):
    # 12-11 11:15: a wrong finger beep while WhatsApp was open; the mark could not tell a phone grip from a bite.
    kind, base, rows, _ = record(tmp_path, "wrong", frames(2, in_zone=True, hands=1, tips_in=1, gap=0.0, tip=4))
    assert (rows[0]["hands"], rows[0]["tips_in"], rows[0]["gap"], rows[0]["tip"]) == (1, 1, 0.0, 4)
    old = tmp_path / "2026-12-11-111502-wrong.csv"   # the 10-column format of the first marks
    old.write_text('# base null\n# settings []\nt,face,in_zone,drink,idle,iphone_open,eye_y,face_w,looks_down,sounds\n'
                   '0.0,1,1,0,2.5,0,264.7,84.9,0,fingers\n')
    kind, base, rows, _ = load(old)
    assert rows[0]["in_zone"] == 1 and rows[0]["hands"] == -1     # unknown, never a made-up 0


def test_a_mark_is_judged_with_the_cue_the_guard_ran_with(tmp_path):
    # Audit 12-13: the replay counted a sound at 0.5 s while the live guard waits 3 s for the cue.
    ring, t = Ring(), 0.0
    for r in frames(5) + frames(2, in_zone=True) + frames(5):
        ring.add(t, **r)
        t += 1 / 8
    path = ring.save("missed", None, folder=tmp_path, mix="cue_sound", habits={"fingers": True})
    kind, base, rows, settings = load(path)
    assert settings["mix"] == "cue_sound" and settings["habits"] == {"fingers": True}
    assert not passes(kind, rows, base, settings)[0]   # 2 s at the mouth: cue only, no sound, as live
    assert passes(kind, rows, base)[0]                  # the same frames before the cue: a sound at 0.5 s


def test_with_the_cue_the_phone_still_beeps_at_once(tmp_path):
    # Or 12-11 "beep immediately": the cue shows, the phone sound does not wait for it.
    from marks import replay
    rows = [dict(r, t=i / 8) for i, r in enumerate(frames(1, iphone_open=True, idle=5.0))]
    settings = {"args": ["--phone-hold", "0", "--phone-hands-off", "1"], "mix": "cue_sound", "habits": {}}
    assert replay(rows, None, settings)[0] == (0.0, "phone")


def test_the_sounds_in_a_ring_are_read_from_the_sounds_column(tmp_path):
    # 12-11 the hand columns went after "sounds"; the mark message read the last column and would crash.
    ring = Ring()
    ring.add(0.0, **frames(1, in_zone=True, sounds="fingers+phone")[0], hands=1, tips_in=1, gap=0.0, tip=4)
    assert ring.heard() == {"fingers", "phone"}


def test_a_nose_beep_in_a_mark_replays_with_its_nose_gap_and_wait(tmp_path):
    # 12-15 "beeping for no reason": marks had no nostril gap, so a nose beep never replayed. Wait 1 s is saved too.
    from marks import replay
    ring = Ring()
    for i, r in enumerate(frames(3, nose=0.05, sounds="")):
        ring.add(i / 8, **r)
    path = ring.save("wrong", None, folder=tmp_path, mix="cue_sound", habits={"nose": True}, wait=1.0)
    _, base, rows, settings = load(path)
    assert rows[0]["nose"] == 0.05 and settings["wait"] == 1.0
    sounds = replay(rows, base, settings)
    assert sounds and sounds[0][1] == "nose" and sounds[0][0] - rows[0]["t"] < 2.0  # wait 1 s, not the 3 s default
    far = [dict(r, nose=0.5) for r in rows]
    assert not replay(far, base, settings)
