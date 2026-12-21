"""Marks: "wrong beep" (Control-Option-Command-F) and "it missed" (Control-Option-Command-M).

The guard keeps the last 60 s of numbers per frame (never pictures, never key names, never app names). A press
saves them to marks/<time>-wrong.csv or -missed.csv. test_replay.py replays every mark through the CURRENT rules:
- wrong: the kinds of sound that played in the 20 s before the press must not play again.
- missed: some sound must play somewhere in the 60 s.
A mark listed in marks/fixed.txt must pass; any other mark is a known failure (xfail) until its fix lands.
marks/ is private: never committed.
"""
import csv
import json
import os
from collections import deque
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
MARKS = Path(os.environ.get("NAILGUARD_HOME") or HERE) / "marks"  # beside your settings (see nail_guard.DATA)
FLAGS = {"mark_wrong": "wrong", "mark_missed": "missed"}  # flag file the shortcut creates -> mark kind
WINDOW = 60.0
WRONG_LOOKBACK = 20.0
COLUMNS = ["t", "face", "in_zone", "drink", "idle", "iphone_open", "eye_y", "face_w", "looks_down", "sounds"]
# Hand shape (added 12-11): hands seen, fingertips inside the mouth box, gap of the nearest tip in face widths,
# and which tip it is (4 thumb, 8 index, 12 middle, 16 ring, 20 little). Tells a phone grip from a bite.
# -1 = not recorded (older marks) or no hand.
# nose (added 12-15): nearest fingertip to the nostrils in face widths, the nose habit's own measure.
HAND = ["hands", "tips_in", "gap", "tip", "nose"]


class Ring:
    """The last 60 s of frame numbers."""

    def __init__(self, window=WINDOW):
        self.window, self.rows = window, deque()

    def add(self, t, face, in_zone, drink, idle, iphone_open, eye_y, face_w, looks_down, sounds,
            hands=-1, tips_in=-1, gap=-1.0, tip=-1, nose=-1.0):
        self.rows.append([round(t, 3), int(face), int(in_zone), int(drink), round(min(idle, 999.0), 2),
                          int(iphone_open), round(eye_y, 1), round(face_w, 1), int(looks_down), sounds,
                          int(hands), int(tips_in), round(gap, 3), int(tip),
                          round(nose, 3) if nose != float("inf") else -1.0])
        while self.rows and t - self.rows[0][0] > self.window:
            self.rows.popleft()

    def heard(self):
        """The kinds of sound that played in the ring."""
        return {k for r in self.rows for k in r[len(COLUMNS) - 1].split("+") if k}

    def save(self, kind, base, folder=MARKS, now=None, settings=(), mix="sound", habits=None, wait=None, once=False):
        """Writes the ring as one mark. Times become seconds before the press. Returns the path.
        settings: the timing flags the guard ran with; mix and habits: the app's settings at the press."""
        folder.mkdir(exist_ok=True)
        now = now or datetime.now()
        path = folder / f"{now:%Y-%m-%d-%H%M%S}-{kind}.csv"
        end = self.rows[-1][0] if self.rows else 0.0
        with open(path, "w", newline="") as f:
            f.write(f"# base {json.dumps(base)}\n# settings {json.dumps(list(settings))}\n"
                    f"# rules {json.dumps({'mix': mix, 'habits': habits or {}, 'wait': wait, 'once': once})}\n")
            w = csv.writer(f)
            w.writerow(COLUMNS + HAND)
            for r in self.rows:
                w.writerow([round(r[0] - end, 3)] + r[1:])
        return path


def load(path):
    """(kind, base, rows, settings) of a saved mark; rows as dicts with numbers. settings: {"args": timing
    flags, "mix", "habits"}. Marks before the cue (12-13) ran as mix "sound", every habit on."""
    lines = Path(path).read_text().splitlines()
    base = json.loads(lines[0].removeprefix("# base "))
    settings, skip = {"args": [], "mix": "sound", "habits": {}}, 1
    if lines[1].startswith("# settings "):  # the timing flags the guard ran with (marks before 12-11 11:00 lack it)
        settings["args"], skip = json.loads(lines[1].removeprefix("# settings ")), 2
    if lines[skip].startswith("# rules "):
        settings.update(json.loads(lines[skip].removeprefix("# rules ")))
        skip += 1
    rows = []
    for r in csv.DictReader(lines[skip:]):
        row = {k: (r[k] if k == "sounds" else float(r[k])) for k in COLUMNS}
        row.update({k: float(r[k]) if r.get(k) not in (None, "") else -1.0 for k in HAND})
        rows.append(row)
    kind = "wrong" if Path(path).stem.endswith("-wrong") else "missed"
    return kind, base, rows, settings


def replay(rows, base, settings=None):
    """Runs the guard's own per-frame rules (nail_guard.Rules: trackers and cues) over a mark's numbers.
    Returns [(t, kind)] for every sound that would play."""
    from nail_guard import CUE_WAIT, NOSE_NEAR, NOSE_SPLIT, Rules, is_slouching, parser
    settings = settings or {"args": [], "mix": "sound", "habits": {}}
    rules = Rules(parser().parse_args(list(settings["args"])), emit=lambda *words: None)
    posture_on = settings["habits"].get("posture", True)
    out = []
    for r in rows:
        face = bool(r["face"])
        slouched = (posture_on and face and base is not None and is_slouching(r["eye_y"], r["face_w"], base)
                    and not (r["looks_down"] or r["iphone_open"]))
        hit, nose = bool(r["in_zone"]) and not r["drink"], r.get("nose", -1.0)
        if nose >= 0:  # recorded (12-15 on): the live loop's nose split; older marks have no nose numbers
            hit = hit and nose >= NOSE_SPLIT
        at_nose = settings["habits"].get("nose", True) and 0 <= nose < NOSE_NEAR
        for kind in rules.step(r["t"], hit, face, bool(r["iphone_open"]), r["idle"], slouched, settings["mix"],
                               at_nose, settings.get("wait") or CUE_WAIT, settings.get("once", False)):
            out.append((r["t"], kind))
    return out


def passes(kind, rows, base, settings=None):
    """(ok, why) for one mark under the current rules."""
    sounds = replay(rows, base, settings)
    if kind == "missed":
        return bool(sounds), f"{len(sounds)} sounds in the 60 s"
    heard = {k for r in rows if r["t"] >= -WRONG_LOOKBACK for k in r["sounds"].split("+") if k}
    again = [(t, k) for t, k in sounds if t >= -WRONG_LOOKBACK and k in heard]
    return not again, f"wrong kinds {sorted(heard)}; replayed again: {again[:5]}"
