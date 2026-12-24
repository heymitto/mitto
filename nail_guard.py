"""Mitto: watches the Mac camera and alerts when a fingertip stays at the mouth.

Runs without a window by default. Ctrl+C stops it and prints the session summary.
  .venv/bin/python nail_guard.py            # background mode
  .venv/bin/python nail_guard.py --show     # with a camera window, to tune
"""
import argparse
import csv
import json
import re
import os
from collections import deque
import subprocess
import time
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODELS = HERE / "models"
# Your settings, counts and keys: here, or where the packed app says (~/Library/Application Support/Mitto).
DATA = Path(os.environ.get("NAILGUARD_HOME") or HERE)
LOG = DATA / "bites.csv"
CAMERA_ONLY = DATA / "camera_only"  # power_check.py only: camera on, no models, to measure the camera alone
PAUSED = DATA / "paused"  # while this file exists the camera is off; the shortcut adds and removes it
AUTO_PAUSE = DATA / "paused_app"  # the app writes the name of a chosen app while it is in front (Settings › General)
POSTURE = DATA / "posture.json"  # your straight-sitting eye height and face width, saved by the shortcut
CALIBRATE = DATA / "calibrate"  # the shortcut creates it; the guard then saves posture.json and deletes it
POSTURE_STALE = DATA / "posture_stale"  # why the saved posture no longer fits (camera, size, screen moved); the app asks again
CALIBRATE_WAIT = 15.0  # seconds a save may wait for a still face; an older press is dropped, never saved later at random
EYES = (33, 263)  # outer eye corners
SLOUCH_DROP = 0.25  # head lower than straight by this x face width
SLOUCH_CLOSER = 1.15  # or face this much bigger: leaning in to the screen

# Face mesh points: lip corners, top of upper lip, bottom of lower lip; cheek edges for face width.
LIP_POINTS = (61, 291, 0, 17, 13, 14)
FACE_LEFT, FACE_RIGHT = 234, 454
FINGERTIPS = (4, 8, 12, 16, 20)
PIP = {4: 3, 8: 6, 12: 10, 16: 14, 20: 18}  # each fingertip's middle joint
# The zone starts this far below the mouth centre (x face width). Measured 12-08 in a labeled session:
# bites sat at the lower lip (fingertip ~0.10 below the centre); nose scratches and sips at the centre or
# above. Replayed, 0.06 kept 3 of 3 bites and dropped 3 of 3 nose scratches.
LOW_START = 0.02  # 12-13 live: biting the little finger, the tip sat just above 0.06 in 102 of 193 frames
DEFAULT_MARGIN = 0.10  # mouth box padding, x face width. 0.03 missed most bites in a measured trace (2 of 5)
NOSTRILS = (98, 327)
# Nose session 12-15 (docs/nose-session-2026-12-15.md), fingertip to the nostrils' centre in face widths:
NOSE_NEAR = 0.10  # closer = picking: 5 of 5 picks, 0 of 12 bites, 0 of 3 scratches
NOSE_SPLIT = 0.18  # a mouth-box hit this close is the nose, not a bite: picks sounding as fingers 4 of 5 -> 1, bites 12 of 12


def face_width(face_px):
    """Cheek to cheek, in pixels: the unit every distance here is measured in."""
    return abs(face_px[FACE_RIGHT][0] - face_px[FACE_LEFT][0])


def face_model(blendshapes=True, matrixes=False):
    """The face finder in video mode, as the guard and every session run it."""
    from mediapipe.tasks.python import BaseOptions, vision
    return vision.FaceLandmarker.create_from_options(vision.FaceLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(MODELS / "face_landmarker.task")),
        running_mode=vision.RunningMode.VIDEO, num_faces=1, output_face_blendshapes=blendshapes,
        output_facial_transformation_matrixes=matrixes))


def hand_model(video=True, **confidence):
    """The hand finder, two hands. confidence: min_hand_detection_confidence and the like (default 0.5)."""
    from mediapipe.tasks.python import BaseOptions, vision
    mode = vision.RunningMode.VIDEO if video else vision.RunningMode.IMAGE
    return vision.HandLandmarker.create_from_options(vision.HandLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(MODELS / "hand_landmarker.task")),
        running_mode=mode, num_hands=2, **confidence))


def object_model(threshold, names):
    """The object finder (COCO names), one picture at a time."""
    from mediapipe.tasks.python import BaseOptions, vision
    return vision.ObjectDetector.create_from_options(vision.ObjectDetectorOptions(
        base_options=BaseOptions(model_asset_path=str(MODELS / "efficientdet_lite0.tflite")),
        running_mode=vision.RunningMode.IMAGE, score_threshold=threshold, category_allowlist=sorted(names)))


def mouth_zone(face_px, margin):
    """The lower lip: from just below the mouth centre to `margin` x face width under the lips; sides grown by margin."""
    xs = [face_px[i][0] for i in LIP_POINTS]
    ys = [face_px[i][1] for i in LIP_POINTS]
    face_w = face_width(face_px)
    pad = margin * face_w
    centre_y = (face_px[0][1] + face_px[17][1]) / 2
    return (min(xs) - pad, centre_y + LOW_START * face_w, max(xs) + pad, max(ys) + pad)


def nose_gap(face_px, hands_px):
    """The fingertip nearest the nostrils' centre, in face widths. No hands: infinity."""
    fw = face_width(face_px) or 1.0
    cx = (face_px[NOSTRILS[0]][0] + face_px[NOSTRILS[1]][0]) / 2
    cy = (face_px[NOSTRILS[0]][1] + face_px[NOSTRILS[1]][1]) / 2
    return min((((h[t][0] - cx) ** 2 + (h[t][1] - cy) ** 2) ** 0.5 / fw for h in hands_px for t in FINGERTIPS),
               default=float("inf"))


FACE_HOLD_START = 2.0  # s: the face habit's default; a hand resting on a cheek is common, so it waits longer than a bite
HAND_DEPTH = 1.0  # wrist to middle knuckle over face width: above it the hand is nearer the camera than the face.
# shortcut: HAND_DEPTH is not measured yet (Or 12-20 "add face"); measure on a session of touches and waves, then tune.


def face_touch(face_px, hands_px, zone):
    """A fingertip on the face (forehead to chin, cheek to cheek), outside the mouth box and away from the nostrils,
    on a hand about as far from the camera as the face. Mouth and nose have their own habits, so a touch sounds once."""
    fw = face_width(face_px) or 1.0
    xs, ys = [p[0] for p in face_px], [p[1] for p in face_px]
    x0, y0, x1, y1 = min(xs), min(ys), max(xs), max(ys)
    nx = (face_px[NOSTRILS[0]][0] + face_px[NOSTRILS[1]][0]) / 2
    ny = (face_px[NOSTRILS[0]][1] + face_px[NOSTRILS[1]][1]) / 2
    for hand in hands_px:
        if ((hand[0][0] - hand[9][0]) ** 2 + (hand[0][1] - hand[9][1]) ** 2) ** 0.5 / fw > HAND_DEPTH:
            continue  # a hand held up near the camera, in front of the face, not on it
        for tip in FINGERTIPS:
            x, y = hand[tip]
            if not (x0 <= x <= x1 and y0 <= y <= y1):
                continue
            if zone and zone[0] <= x <= zone[2] and zone[1] <= y <= zone[3]:
                continue
            if ((x - nx) ** 2 + (y - ny) ** 2) ** 0.5 / fw < NOSE_SPLIT:
                continue
            return True
    return False


def finger_in_zone(zone, hands_px):
    """A fingertip inside the mouth box. Only tips count: joints near the lips are a hand on the cheek."""
    x0, y0, x1, y1 = zone
    for hand in hands_px:
        for tip in FINGERTIPS:
            x, y = hand[tip]
            if x0 <= x <= x1 and y0 <= y <= y1:
                return True
    return False


FACE_HOLD = 60.0  # s: while an app is open, a face seen this recently still counts as you at the desk


def at_desk(face_now, last_face, iphone_open, now):
    """Face in this picture. While an iPhone app is open, also a face seen in the last 60 s: with the phone
    in the lap, sitting close, the face was found in only 34% of frames (session 12-08)."""
    return face_now or (iphone_open and now - last_face <= FACE_HOLD)


def phone_alert(iphone_open, at_desk, idle, now, phone, hands_off=2.0):
    """True when the phone sound plays now. Only the iPhone says "phone": the laptop camera never sees the
    hands or the phone (sessions 2026-12-08, hands in view 0%), so looking down alone never counts (pick A).
    It counts with your face at the desk and no key or mouse input for `hands_off` s (a setting)."""
    return phone.update(iphone_open and at_desk and idle >= hands_off, now)


class TypingEndsOpen:
    """True once Mac input (keys, mouse, scrolling) has gone on for 1 s in a row: the phone is down, so an
    "open" that never got its "closed" ends (12-10 12:36 and 12-11 08:57: an open with no close, the phone
    sound every few seconds while reading the Mac). 3 s of typing was too strict: scrolling never ended it."""

    def __init__(self, seconds=1.0):
        self.seconds, self.since = seconds, None

    def update(self, idle, now):
        if idle >= 1:
            self.since = None
            return False
        if self.since is None:
            self.since = now - idle
        return now - self.since >= self.seconds


class BiteTracker:
    """Turns per-frame hits into bites: a hit held `hold` seconds starts one; `release` seconds clear ends it."""

    def __init__(self, hold, release, repeat):
        self.hold, self.release, self.repeat = hold, release, repeat
        self.first_hit = None
        self.last_hit = None
        self.active_since = None
        self.last_alert = None
        self.bites = []  # (start, seconds)
        self.started_now = False

    def update(self, hit, now):
        """Returns True when an alert should sound now."""
        if hit:
            self.last_hit = now
            if self.first_hit is None:
                self.first_hit = now
            if self.active_since is None and now - self.first_hit >= self.hold:
                self.active_since = self.first_hit
                self.last_alert = now
                self.started_now = True  # the first sound of this run (the log names only that one)
                return True
            if self.active_since is not None and now - self.last_alert >= self.repeat:
                self.last_alert = now
                self.started_now = False
                return True
            return False
        if self.last_hit is not None and now - self.last_hit >= self.release:
            if self.active_since is not None:
                self.bites.append((self.active_since, self.last_hit - self.active_since))
            self.first_hit = self.last_hit = self.active_since = self.last_alert = None
        return False

    def close(self):
        """Ends a bite in progress and forgets the hand, so a pause never joins two touches."""
        if self.active_since is not None:
            self.bites.append((self.active_since, self.last_hit - self.active_since))
        self.first_hit = self.last_hit = self.active_since = self.last_alert = None


CUE_WAIT = 3.0  # s the cue shows before the sound (Or 12-13: "3 s")
CUE_FREEZE = 0.1  # s unseen (the first frame without the hand): the cue fades out, the line still moving (Or 12-13)
CUE_GRACE = 1.0  # s unseen: the cue leaves; seen again before that, it fades back in
SETTINGS = DATA / "settings.json"  # written by the Mitto app (Settings window); read live by the guard
HABITS = ("fingers", "nose", "face", "phone", "posture")
# Settings › each habit page, "What counts": the steps the app offers. Today's value is the default.
STEPS = {"hold": {"fingers": (0.5, 1.0, 2.0), "nose": (0.5, 1.0, 2.0), "face": (1.0, 2.0, 5.0), "posture": (5.0, 10.0, 30.0)},
         "near": {"nose": (0.06, 0.10, 0.14)}, "drop": {"posture": (0.15, 0.25, 0.35)},
         "hands_off": {"phone": (1.0, 2.0, 5.0)}}


def pick(v, habit):
    """A setting given for every habit at once, or one per habit."""
    return v[habit] if isinstance(v, dict) else v


def ui(*words):
    """One line for the Mitto app, which reads the guard's output: @ui cue fingers on, @ui sound phone."""
    print("@ui", *words, flush=True)


class Cue:
    """The cue before the sound for one habit. Cue on when its tracker starts a run; the first sound once the
    run has lasted `wait` s, then the tracker's own repeats; cue off when the run ends.
    mix: cue_sound (the default) | cue (never a sound) | sound (no cue, today's timing)."""

    def __init__(self, habit, emit=ui):
        self.habit, self.emit = habit, emit
        self.on_at = self.seen_at = self.held_at = None
        self.sounded = self.first = False

    def off(self):
        if self.on_at is not None:
            self.emit("cue", self.habit, "off")
        self.on_at = self.seen_at = self.held_at = None
        self.sounded = False

    def update(self, due, tracker, now, mix, wait=CUE_WAIT, once=False):
        """due: the tracker's answer this frame. once: only the first sound of a run. Returns True when the sound plays now."""
        if mix == "sound":
            self.off()
            self.first = due and tracker.started_now
            return due and (tracker.started_now or not once)
        if due and self.on_at is None:  # any due sound reopens a cue the run lost (key press, camera drop, mix change)
            self.on_at, self.sounded = now, False
            self.emit("cue", self.habit, "on")
        self.first = False
        if self.on_at is None:
            return False
        if tracker.last_hit is not None:  # the tracker forgets it 0.6 s after the hand leaves
            self.seen_at = tracker.last_hit
        gone = now - self.seen_at
        if gone >= max(CUE_GRACE, tracker.release):  # the cue lives as long as the run: a phone key press keeps it
            self.off()
            return False
        if gone >= CUE_FREEZE:  # the app fades the cue out; no sound while the hand is unseen
            if self.held_at is None:
                self.held_at = now
                self.emit("cue", self.habit, "hold", f"{now - self.on_at:.2f}")
            return False
        if self.held_at is not None:
            self.held_at = None
            self.emit("cue", self.habit, "run", f"{now - self.on_at:.2f}")
        if mix == "cue" or now - self.on_at < wait:
            return False
        if not self.sounded:  # the first sound at +wait, even between the tracker's repeats
            self.sounded = self.first = True
            return True
        return due and not tracker.started_now and not once  # a fresh start after the cue's own first sound is no second beep


class Rules:
    """Every per-frame decision about sounds: the three trackers, their cues and the face memory for the phone.
    The live loop and marks.replay both run this, so a replayed mark hears exactly what the guard would."""

    PHONE_WAIT = 0.0  # Or 12-11: the phone beeps at once ("beep immediately"); the cue still shows

    def __init__(self, args, emit=ui):
        self.fingers = BiteTracker(args.hold, release=0.6, repeat=args.repeat)
        self.phone = BiteTracker(args.phone_hold, release=1.5, repeat=args.phone_repeat)
        self.posture = BiteTracker(args.posture_hold, release=3.0, repeat=30.0)
        self.nose = BiteTracker(args.hold, release=0.6, repeat=args.repeat)
        self.face = BiteTracker(FACE_HOLD_START, release=0.6, repeat=args.repeat)
        self.cues = {h: Cue(h, emit) for h in HABITS}
        self.hands_off = args.phone_hands_off
        self.last_face = float("-inf")
        self.desk = self.phone_due = False

    def tune(self, per):
        """Settings › each habit's "What counts": how long before a touch or a slouch counts, hands off the Mac."""
        self.fingers.hold, self.nose.hold = per["fingers"]["hold"], per["nose"]["hold"]
        self.face.hold = per.get("face", {}).get("hold", self.face.hold)  # marks saved before face (12-20) have none
        self.posture.hold, self.hands_off = per["posture"]["hold"], per["phone"]["hands_off"]

    def step(self, now, hit, face, iphone_open, idle, slouched, mix, nose=False, wait=CUE_WAIT, once=False, touch=False):
        """One frame. mix, wait (seconds from cue to sound) and once (one sound per run): one value for every
        habit, or one per habit (Settings). A single wait leaves the phone at PHONE_WAIT. Returns the habits whose sound plays now."""
        phone_wait = wait["phone"] if isinstance(wait, dict) else self.PHONE_WAIT

        def cue(h, due, tracker, w):
            return self.cues[h].update(due, tracker, now, pick(mix, h), w, pick(once, h))
        sounds = []
        if cue("fingers", self.fingers.update(hit, now), self.fingers, pick(wait, "fingers")):
            sounds.append("fingers")
        if cue("nose", self.nose.update(nose, now), self.nose, pick(wait, "nose")):
            sounds.append("nose")
        if cue("face", self.face.update(touch, now), self.face, pick(wait, "face")):
            sounds.append("face")
        if face:
            self.last_face = now
        self.desk = at_desk(face, self.last_face, iphone_open, now)
        self.phone_due = phone_alert(iphone_open, self.desk, idle, now, self.phone, self.hands_off)
        if cue("phone", self.phone_due, self.phone, phone_wait):
            sounds.append("phone")
        if cue("posture", self.posture.update(slouched, now), self.posture, pick(wait, "posture")):
            sounds.append("posture")
        return sounds

    def close(self):
        """Camera off: end every run and every cue, so a pause never joins two touches."""
        for t in (self.fingers, self.nose, self.face, self.phone, self.posture):
            t.close()
        for c in self.cues.values():
            c.off()


PHONE_MODES = ("apps", "unlocked", "strict")  # Settings › Phone (board 3A)
DAYS = {"every": range(7), "weekdays": range(5), "weekend": (5, 6)}  # Monday = 0


def phone_mode_now(s, now):
    """The mode for this minute: the first of your hours that holds it, else the main mode. Hours past midnight
    (22:00-02:00) belong to the day they started on."""
    hm = now.strftime("%H:%M")
    for w in s["phone_hours"]:
        start, end = w["start"], w["end"]
        if start <= end and start <= hm < end and now.weekday() in DAYS[w["days"]]:
            return w["mode"]
        if start > end and ((hm >= start and now.weekday() in DAYS[w["days"]])
                            or (hm < end and (now.weekday() - 1) % 7 in DAYS[w["days"]])):
            return w["mode"]
    return s["phone_mode"]


def load_settings(path, args):
    """The app's settings over the command line's. Missing or broken file: the command line alone, no cue."""
    s = {"habits": {h: True for h in HABITS}, "mix": "sound",
         "sounds": default_sounds(args),
         "phone_mode": args.phone_mode, "phone_hours": [], "wait": CUE_WAIT, "once": False, "camera": args.camera}
    counts = {"fingers": {"hold": args.hold}, "nose": {"hold": args.hold, "near": NOSE_NEAR}, "face": {"hold": FACE_HOLD_START},
              "posture": {"hold": args.posture_hold, "drop": SLOUCH_DROP}, "phone": {"hands_off": args.phone_hands_off}}
    s["per"] = {h: {"mix": "sound", "wait": Rules.PHONE_WAIT if h == "phone" else CUE_WAIT, "once": False, **counts[h]}
                for h in HABITS}
    try:
        got = json.loads(Path(path).read_text())
    except FileNotFoundError:
        return s
    except (OSError, ValueError) as e:
        print(f"Settings not read ({e}): using run.sh.", flush=True)
        return s
    s["habits"].update({h: bool(v) for h, v in got.get("habits", {}).items() if h in HABITS})
    if got.get("mix") in ("cue_sound", "cue", "sound"):
        s["mix"] = got["mix"]
        for p in s["per"].values():
            p["mix"] = got["mix"]
    s["sounds"].update({h: v for h, v in got.get("sounds", {}).items() if h in HABITS and Path(v).exists()})
    if got.get("wait") in (1, 3, 5):  # the shared "Sound after" from before the habit pages (12-16)
        s["wait"] = float(got["wait"])
        for h in ("fingers", "nose", "face", "posture"):
            s["per"][h]["wait"] = s["wait"]
    if isinstance(got.get("once"), bool):  # "Sound once" instead of "Keep sounding until I stop"
        s["once"] = got["once"]
        for p in s["per"].values():
            p["once"] = got["once"]
    if got.get("phone_mode") in PHONE_MODES:
        s["phone_mode"] = got["phone_mode"]
    s["phone_hours"] = [w for w in got.get("phone_hours") or [] if isinstance(w, dict) and w.get("mode") in PHONE_MODES
                        and w.get("days") in DAYS and all(re.fullmatch(r"\d\d:\d\d", str(w.get(k))) for k in ("start", "end"))]
    if isinstance(got.get("camera_index"), int) and got["camera_index"] >= 0:  # Settings › General › Camera
        s["camera"] = got["camera_index"]
    per = got.get("per") if isinstance(got.get("per"), dict) else {}
    for h in HABITS:  # Settings › each habit page: its own values over the shared ones
        mine = per.get(h) if isinstance(per.get(h), dict) else {}
        p = s["per"][h]
        if mine.get("mix") in ("cue_sound", "cue", "sound"):
            p["mix"] = mine["mix"]
        if mine.get("wait") in ((0, 1, 3, 5) if h == "phone" else (1, 3, 5)):
            p["wait"] = float(mine["wait"])
        if isinstance(mine.get("once"), bool):
            p["once"] = mine["once"]
        for k, steps in STEPS.items():
            if h in steps and mine.get(k) in steps[h]:
                p[k] = float(mine[k])
    return s


class LiveSettings:
    """Re-reads the settings file when it changes, checked 5 times a second (a stat; Or 12-19 "even faster")."""

    def __init__(self, path, args):
        self.path, self.args = Path(path), args
        self.mtime, self.checked = None, 0.0
        self.now = load_settings(self.path, args)

    def get(self, now):
        if now - self.checked >= 0.2:
            self.checked = now
            try:
                m = self.path.stat().st_mtime
            except FileNotFoundError:
                m = None
            if m != self.mtime:
                self.mtime = m
                self.now = load_settings(self.path, self.args)
                print(f"Settings: {json.dumps(self.now, sort_keys=True)}", flush=True)
        return self.now


def nearest_tip(zone, hands_px, face_w):
    """(gap, dx, dy, tip): the fingertip nearest the mouth box, in face widths; gap 0 = inside. None: no hands."""
    x0, y0, x1, y1 = zone
    best = None
    for hand in hands_px:
        for tip in FINGERTIPS:
            x, y = hand[tip]
            dx = (x - x1) if x > x1 else (x - x0) if x < x0 else 0.0
            dy = (y - y1) if y > y1 else (y - y0) if y < y0 else 0.0
            gap = (dx * dx + dy * dy) ** 0.5 / face_w
            if best is None or gap < best[0]:
                best = (gap, dx / face_w, dy / face_w, tip)
    return best


def hand_shape(zone, hands_px, face_w):
    """(hands, tips_in, gap, tip) for marks: numbers only, enough to tell a phone grip from a bite."""
    x0, y0, x1, y1 = zone
    tips_in = sum(1 for hand in hands_px for tip in FINGERTIPS
                  if x0 <= hand[tip][0] <= x1 and y0 <= hand[tip][1] <= y1)
    near = nearest_tip(zone, hands_px, face_w or 1.0)
    return (len(hands_px), tips_in, near[0], near[3]) if near else (len(hands_px), 0, -1.0, -1)


DRINKS = {"cup", "bottle", "wine glass"}  # COCO names the cup detector knows


def drink_at_mouth(zone, face_w, boxes):
    """True if a drink's box reaches the mouth: the lips, a little to each side, or just under them."""
    x0, y0, x1, y1 = zone
    ax0, ay0, ax1, ay1 = x0 - 0.3 * face_w, y0, x1 + 0.3 * face_w, y1 + 0.8 * face_w
    return any(bx0 < ax1 and bx1 > ax0 and by0 < ay1 and by1 > ay0 for bx0, by0, bx1, by1 in boxes)


def posture_base(samples, cam, size):
    """Two seconds of sitting straight -> the saved posture, or None if you moved too much to tell (median, so one
    turned head does not move it). cam and size: the saved posture is in this camera's pixels, so it says which."""
    ys, ws = sorted(y for y, _ in samples), sorted(w for _, w in samples)
    y, w = ys[len(ys) // 2], ws[len(ws) // 2]
    if (ys[-1] - ys[0]) / w > 0.15:  # the eyes moved more than 0.15 face widths: not sitting still
        return None
    return {"y": y, "w": w, "cam": cam, "size": list(size)}


def posture_fits(base, cam, size):
    """Why the saved posture does not fit this camera, or None. Posture saved before 12-20 has no cam: trusted."""
    if "cam" in base and base["cam"] != cam:
        return "camera"
    if "size" in base and list(base["size"]) != list(size):
        return "camera"
    return None


class MovedCheck:
    """Slouched without a break for 5 minutes is far likelier a moved screen, lid or chair than 5 minutes of slouching
    the sound never fixed: then posture stops and asks to be saved again. Sitting straight for 5 s starts over."""
    LIMIT, GAP = 300.0, 5.0

    def __init__(self):
        self.since = self.straight = self.last = None

    def update(self, slouched, now):
        if self.last is not None and now - self.last > 60:  # away, paused or posture off meanwhile: start over
            self.since = self.straight = None
        self.last = now
        if slouched:
            self.straight = None
            if self.since is None:
                self.since = now
        else:
            if self.straight is None:
                self.straight = now
            if now - self.straight >= self.GAP:
                self.since = None
        return self.since is not None and now - self.since >= self.LIMIT


def is_slouching(eye_y, face_w, base, drop=SLOUCH_DROP):
    """Compares this frame to the saved straight posture. Pixels: y grows downward. drop: Settings › Posture › How much slouch."""
    return (eye_y - base["y"]) / base["w"] > drop or face_w / base["w"] > SLOUCH_CLOSER


class PhoneWatch:
    """Phone = head lowered AND eyes looking down, against your own recent screen posture.

    Measured 12-08 (a phone session, sessions/2026-12-08-*): on the phone the eyes sat 0.28-0.44 face widths lower than at the
    screen with eyeLookDown ~0.4-0.6; looking at the keyboard only 0.13-0.18 lower. Replayed: 3 of 3 phone
    uses caught, 0 of 2 keyboard glances, 0 of 6 screen stretches.
    """

    DROP = 0.25  # head lower than at the screen, x face width
    EYES_DOWN = 0.30  # MediaPipe eyeLookDown, mean of both eyes
    SCREEN_EYES = 0.25  # below this the frame counts as looking at the screen: it feeds the baseline
    MIN_FRAMES = 40

    def __init__(self, frames=3000):  # ~6 minutes at 8 frames a second
        self.screen = deque(maxlen=frames)

    def looking_at_phone(self, eye_y, face_w, eyes_down):
        ready = len(self.screen) >= self.MIN_FRAMES
        phone = False
        if ready:
            ys = sorted(y for y, _ in self.screen)
            ws = sorted(w for _, w in self.screen)
            drop = (eye_y - ys[len(ys) // 2]) / ws[len(ws) // 2]
            phone = drop >= self.DROP and eyes_down >= self.EYES_DOWN
        if eyes_down < self.SCREEN_EYES:
            self.screen.append((eye_y, face_w))
        return phone


def auto_paused():
    """"while Zoom is open" while the app says a chosen app is in front, else None."""
    try:
        return f"while {AUTO_PAUSE.read_text().strip()} is open"
    except FileNotFoundError:
        return None


def orphaned():
    """True when the process that started the guard is gone (the guard now belongs to launchd, parent 1)."""
    return os.getppid() == 1


def open_camera(cv2, index):
    # The first open asks macOS for the camera and fails while the prompt is up: keep trying.
    cam = cv2.VideoCapture(index)
    if not cam.isOpened():
        print("Waiting for camera access (System Settings > Privacy & Security > Camera).", flush=True)
        ui("state", "off", "no camera access")
    while not cam.isOpened():
        time.sleep(5)
        cam = cv2.VideoCapture(index)
    cam.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
    cam.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
    return cam


DARK = 60  # mean grey below this: a dim room


def dark_room(cv2, frame):
    """In a dim room the camera's grain hides fingers: a light blur brings the hand back (sample photo darkened to
    a mean grey of 14-40: second hand found 5 of 10 times raw, 10 of 10 blurred). Bright frames pass as they are."""
    if cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY).mean() < DARK:
        return cv2.GaussianBlur(frame, (5, 5), 0)
    return frame


PLAYING = {}  # the sound still playing, per habit


def alert(sound, habit=None):
    """Plays the sound; False when it stayed silent. A sound of your own (Settings › a habit › Add sound) plays at
    most 3 s, and the habit's next sound stops it: at a 1 s repeat a long file would otherwise pile up."""
    from mac import mic_in_use
    if mic_in_use():  # a call or a recording: never beep into it
        return False
    old = PLAYING.get(habit)
    if habit and old is not None and old.poll() is None:
        old.terminate()
    PLAYING[habit] = subprocess.Popen(["afplay", "-t", "3", sound], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return True


def default_sounds(args):
    return {"fingers": args.sound, "nose": args.sound, "face": args.sound, "phone": args.phone_sound, "posture": args.posture_sound}


def log_bite(start, seconds):
    new = not LOG.exists()
    with LOG.open("a", newline="") as f:
        w = csv.writer(f)
        if new:
            w.writerow(["started", "seconds"])
        w.writerow([datetime.fromtimestamp(start).isoformat(timespec="seconds"), f"{seconds:.1f}"])


def parser():
    """The command line, and the defaults marks.replay judges every mark by."""
    ap = argparse.ArgumentParser()
    ap.add_argument("--show", action="store_true", help="show the camera window (q to quit)")
    ap.add_argument("--margin", type=float, default=DEFAULT_MARGIN, help="mouth box padding, x face width")
    ap.add_argument("--hold", type=float, default=0.5, help="seconds at the mouth before the alert")
    ap.add_argument("--repeat", type=float, default=1.0, help="seconds between alerts while it goes on")
    ap.add_argument("--fps", type=float, default=8.0, help="frames checked per second (lower = less CPU)")
    ap.add_argument("--camera", type=int, default=0)
    ap.add_argument("--sound", default="/System/Library/Sounds/Basso.aiff")
    ap.add_argument("--posture-sound", default="/System/Library/Sounds/Submarine.aiff")
    ap.add_argument("--phone-sound", default="/System/Library/Sounds/Sosumi.aiff")
    ap.add_argument("--phone-hold", type=float, default=3.0, help="seconds on the phone before the phone sound")
    ap.add_argument("--phone-hands-off", type=float, default=2.0,
                    help="seconds with no key or mouse input before the phone wait starts")
    ap.add_argument("--phone-mode", choices=PHONE_MODES, default="apps",
                    help="apps: a chosen phone app is open (the shortcut). unlocked: any unlocked iPhone screen (Bluetooth)")
    ap.add_argument("--phone-repeat", type=float, default=1.0, help="seconds between phone sounds while you keep looking")
    ap.add_argument("--posture-hold", type=float, default=10.0, help="seconds slouched before the posture sound")
    ap.add_argument("--trace", help="write one row per frame to this CSV (no pictures), to find missed bites")
    return ap


def main():
    args = parser().parse_args()
    trace = None
    if args.trace:
        trace = csv.writer(open(args.trace, "w", newline="", buffering=1))
        trace.writerow(["time", "face", "hands", "gap", "dx", "dy", "tip", "hit", "read_ms", "models_ms"])

    import cv2
    import mediapipe as mp

    def make_models():
        # Fresh models after every pause: video mode tracks the last face and hands it saw, and a stale
        # track from before the pause kept new touches from registering for about a minute.
        return face_model(), hand_model()

    # Looks for a cup only when a fingertip is at the mouth, so it costs nothing the rest of the time.
    cups = object_model(0.2, DRINKS)
    drink_until = 0.0

    face = hands = None
    check = None

    cam, cam_index, seen = None, None, [0, 0]
    rules = Rules(args)
    tracker, phone, posture = rules.fingers, rules.phone, rules.posture
    logged = 0
    started = time.time()
    clock0 = time.monotonic()  # model frame times: never go back when macOS corrects the wall clock
    step = 1.0 / args.fps
    base = json.loads(POSTURE.read_text()) if POSTURE.exists() else None
    moved = MovedCheck()
    samples = []
    phone_watch = PhoneWatch()
    typing = TypingEndsOpen()
    from mac import OffCheck, input_idle
    camera_off = OffCheck()
    off_reason = None
    phone_why, last_phone_beep = None, None
    settings = LiveSettings(SETTINGS, args)
    cues = rules.cues
    unheard = set()  # habits whose run has started sounding but stayed silent so far (a call holds the mic)

    def sound(habit, path):
        if not Path(path).exists():  # your own sound, deleted from ~/nail-guard/sounds since: the default plays
            path = default_sounds(args)[habit]
        if cues[habit].first:
            unheard.add(habit)  # the run's first sound: counted when one of its sounds is actually heard
        if alert(path, habit):
            # Or 12-18: one run that keeps beeping counts once; a cue with no sound never counts. The app counts "first".
            ui("sound", habit, "first" if habit in unheard else "again")
            unheard.discard(habit)
            if habit == "phone":
                link.sounded = True
    print(f"Input idle {input_idle():.0f} s (read from macOS).", flush=True)
    from iphone import PORT, Announce, PhoneLink
    link = PhoneLink()
    try:
        link.serve()
        print(f"iPhone link: listening on port {PORT}.", flush=True)
        Announce(link).start()
    except OSError as e:
        print(f"iPhone link off: {e}", flush=True)
    if base is None:
        print("Posture: off until you sit straight and press Control-Option-Command-P.", flush=True)
    from marks import FLAGS, Ring
    ring = Ring()
    print("Mitto is on. Ctrl+C to stop.", flush=True)
    try:
        while True:
            if orphaned():
                print(f"Launcher gone {datetime.now():%H:%M}: stopping.", flush=True)
                break
            # Paused by the shortcut, or nobody can be at the screen: camera off until that ends.
            reason = "paused" if PAUSED.exists() else auto_paused() or camera_off()
            if reason:
                if cam is not None:
                    cam.release()
                    cam = None
                    rules.close()
                    if args.show:
                        cv2.destroyAllWindows()
                if reason != off_reason:
                    # the log never names an app (PRIVACY.md); the menu does, from the "@ui" line, which is not logged
                    print(f"Camera off {datetime.now():%H:%M}: {'an app you chose is open' if auto_paused() == reason else reason}.", flush=True)
                    ui("state", "off", reason)
                    off_reason = reason
                for flag in FLAGS:  # nothing was watched: a mark now would hold nothing
                    if (DATA / flag).exists():
                        (DATA / flag).unlink()
                        print(f"Mark not saved {datetime.now():%H:%M:%S}: the camera is off.", flush=True)
                time.sleep(0.5)
                continue
            if off_reason:
                link.reset(older_than=300)  # a "closed" sent while the Mac slept never arrived; a fresh open stays
            off_reason = None
            st = settings.get(time.time())
            if cam is not None and st["camera"] != cam_index:  # another camera chosen in Settings
                cam.release()
                cam = None
                rules.close()
            if cam is None:
                if face is not None:
                    face.close()
                    hands.close()
                face, hands = make_models()
                cam_index = st["camera"]
                cam = open_camera(cv2, cam_index)
                check = [0, 0, time.time()]
                seen = [0, 0]
                print(f"On {datetime.now():%H:%M}. Camera on.", flush=True)
                ui("state", "on")
            t0 = time.time()
            ok, frame = cam.read()
            t_read = time.time()
            if not ok:
                # Lid closed, after sleep, or another app took the camera: let go and try again in 5 s.
                cam.release()
                cam = None
                rules.close()
                print(f"Camera stopped sending frames {datetime.now():%H:%M}. Trying again in 5 s.", flush=True)
                time.sleep(5)
                continue
            if CAMERA_ONLY.exists():
                time.sleep(max(0.0, step - (time.time() - t0)))
                continue
            frame = dark_room(cv2, cv2.flip(frame, 1))
            h, w = frame.shape[:2]
            image = mp.Image(image_format=mp.ImageFormat.SRGB, data=cv2.cvtColor(frame, cv2.COLOR_BGR2RGB))
            ts = int((time.monotonic() - clock0) * 1000)
            on, per = st["habits"], st["per"]
            rules.tune(per)
            f_res = face.detect_for_video(image, ts)
            h_res = hands.detect_for_video(image, ts) if on["fingers"] or on["nose"] or on["face"] else None  # all off: no hand model work
            t_models = time.time()

            zone, hit, at_nose, gap, touch = None, False, False, -1.0, False
            hands_px = [[(p.x * w, p.y * h) for p in hand] for hand in h_res.hand_landmarks] if h_res else []
            if f_res.face_landmarks:
                face_px = [(p.x * w, p.y * h) for p in f_res.face_landmarks[0]]
                zone = mouth_zone(face_px, args.margin)
                hit = finger_in_zone(zone, hands_px)
                if hit and t0 >= drink_until:
                    boxes = [(d.bounding_box.origin_x, d.bounding_box.origin_y,
                              d.bounding_box.origin_x + d.bounding_box.width,
                              d.bounding_box.origin_y + d.bounding_box.height) for d in cups.detect(image).detections]
                    if drink_at_mouth(zone, face_width(face_px), boxes):
                        drink_until = t0 + 3.0  # a sip: hands at the mouth are the drink for 3 s
                if t0 < drink_until:
                    hit = False
                gap = nose_gap(face_px, hands_px)
                at_nose = on["nose"] and gap < per["nose"]["near"]
                hit = hit and on["fingers"] and gap >= NOSE_SPLIT  # a finger at the nostrils is the nose, not a bite
                touch = on["face"] and t0 >= drink_until and face_touch(face_px, hands_px, zone)
            if trace is not None:
                near = nearest_tip(zone, hands_px, face_width(face_px) or 1.0) \
                    if zone else None
                trace.writerow([f"{datetime.fromtimestamp(t0):%H:%M:%S.%f}"[:12], int(bool(zone)), len(hands_px)]
                               + ([f"{near[0]:.3f}", f"{near[1]:.3f}", f"{near[2]:.3f}", near[3]] if near else ["", "", "", ""])
                               + [int(hit), round((t_read - t0) * 1000), round((t_models - t_read) * 1000)])
            if check is not None:
                check[0] += 1
                check[1] += bool(f_res.face_landmarks)
                if t0 - check[2] >= 5:
                    print(f"Check: face found in {check[1]} of {check[0]} frames since the camera came on.", flush=True)
                    check = None
            seen[0] += 1  # the app's "Sees your face in N of 40 frames" (Settings › General, the menu)
            seen[1] += bool(f_res.face_landmarks)
            if seen[0] == 40:
                ui("face", seen[1], 40)
                seen = [0, 0]

            slouched = looks_down = False
            eye_y = face_w = 0.0
            idle = input_idle()
            mode = phone_mode_now(st, datetime.now())
            iphone_open = on["phone"] and link.using(mode)
            if typing.update(idle, t0) and iphone_open and mode == "apps":
                link.reset()
                iphone_open = False
                print(f"iPhone: open ended by Mac use {datetime.now():%H:%M:%S}.", flush=True)
            if f_res.face_landmarks:
                eye_y = (face_px[EYES[0]][1] + face_px[EYES[1]][1]) / 2
                face_w = face_width(face_px)
                shapes = {c.category_name: c.score for c in f_res.face_blendshapes[0]}
                eyes_down = (shapes["eyeLookDownLeft"] + shapes["eyeLookDownRight"]) / 2
                looks_down = phone_watch.looking_at_phone(eye_y, face_w, eyes_down)  # only to spare the posture sound
                if CALIBRATE.exists():
                    samples.append((eye_y, face_w))
                    if len(samples) >= 2 * args.fps:  # two seconds of sitting straight
                        got = posture_base(samples, cam_index, (w, h))
                        samples = []
                        if got is None:
                            print("Posture: you moved while saving; keep still for two seconds.", flush=True)
                        else:
                            base = got
                            POSTURE.write_text(json.dumps(base))
                            CALIBRATE.unlink()
                            POSTURE_STALE.unlink(missing_ok=True)
                            moved = MovedCheck()
                            posture.close()
                            alert("/System/Library/Sounds/Tink.aiff")
                            print(f"Posture saved {datetime.now():%H:%M}: eyes at {base['y']:.0f} px, "
                                  f"face {base['w']:.0f} px wide.", flush=True)
                elif base is not None and on["posture"] and not POSTURE_STALE.exists():
                    why = posture_fits(base, cam_index, (w, h))
                    raw = why is None and is_slouching(eye_y, face_w, base, per["posture"]["drop"])
                    if why is None and moved.update(raw, t0):
                        why = "moved"
                    if why:
                        POSTURE_STALE.write_text(why)
                        posture.close()
                        print(f"Posture: off until saved again ({why}).", flush=True)
                    else:
                        slouched = raw and not (looks_down or iphone_open)  # the phone sound covers it
            if CALIBRATE.exists() and time.time() - CALIBRATE.stat().st_mtime > CALIBRATE_WAIT:
                CALIBRATE.unlink(missing_ok=True)  # no still face in time: never save later, at a random moment
                samples = []
                print("Posture not saved: no still face seen.", flush=True)
            phone_was = phone.active_since is not None
            mix, wait, once = ({h: per[h][k] for h in HABITS} for k in ("mix", "wait", "once"))
            sounds = rules.step(t0, hit, bool(f_res.face_landmarks), iphone_open, idle, slouched, mix, at_nose, wait, once, touch)
            for habit in sounds:
                sound(habit, st["sounds"][habit])
            if "phone" in sounds:
                last_phone_beep = datetime.now()
            for habit in sounds:
                if cues[habit].first:
                    extra = f", app open since {link.opened_at()}" if habit == "phone" else ""
                    print(f"Sound: {habit} {datetime.now():%H:%M:%S}{extra}.", flush=True)
            if rules.phone_due:
                phone_why = None  # still due: a short blip of input was not the stop
            elif phone_was and phone_why is None:  # the first frame the phone sound stops being due
                phone_why = ("app closed or phone locked" if not iphone_open else
                             "hands back on the Mac" if idle < rules.hands_off else
                             "face gone" if not rules.desk else None)
            if phone.active_since is None:
                if phone_was:  # how the stop went: the last beep, and why it stopped
                    beep = f"last beep {last_phone_beep:%H:%M:%S}" if last_phone_beep else "no beep (stopped during the cue)"
                    print(f"Sound: phone stopped, {beep}: {phone_why or 'unknown'}.", flush=True)
                phone_why, last_phone_beep = None, None
            while logged < len(tracker.bites):
                log_bite(*tracker.bites[logged])
                logged += 1
            shape = hand_shape(zone, hands_px, face_w) if zone else (len(hands_px), -1, -1.0, -1)
            ring.add(t0, bool(f_res.face_landmarks), finger_in_zone(zone, hands_px) if zone else False,
                     t0 < drink_until, idle, iphone_open, eye_y, face_w, looks_down, "+".join(sounds), *shape, gap)
            for flag, kind in FLAGS.items():
                if (DATA / flag).exists():
                    (DATA / flag).unlink()
                    timing = ["--hold", per["fingers"]["hold"], "--repeat", args.repeat, "--phone-hold", args.phone_hold,
                              "--phone-hands-off", per["phone"]["hands_off"], "--phone-repeat", args.phone_repeat,
                              "--posture-hold", per["posture"]["hold"]]  # the values in use, so a replay hears the same
                    path = ring.save(kind, base, settings=[str(v) for v in timing], mix=mix, habits=on,
                                     wait=wait, once=once)
                    alert("/System/Library/Sounds/Tink.aiff")
                    print(f"Mark saved {datetime.now():%H:%M:%S}: {kind}, sounds in it: "
                          f"{sorted(ring.heard()) or 'none'} ({path.name}).",
                          flush=True)

            if args.show:
                if zone:
                    color = (0, 0, 255) if hit else (0, 200, 0)
                    cv2.rectangle(frame, (int(zone[0]), int(zone[1])), (int(zone[2]), int(zone[3])), color, 2)
                for hand in hands_px:
                    for i in FINGERTIPS:
                        cv2.circle(frame, (int(hand[i][0]), int(hand[i][1])), 4, (255, 200, 0), -1)
                cv2.putText(frame, f"bites: {len(tracker.bites) + (tracker.active_since is not None)}",
                            (12, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.8, (255, 255, 255), 2)
                cv2.imshow("Mitto", frame)
                if cv2.waitKey(1) & 0xFF == ord("q"):
                    break
            time.sleep(max(0.0, step - (time.time() - t0)))
    except KeyboardInterrupt:
        print("\nStopped by Ctrl+C.", flush=True)  # the normal way to stop; the summary follows
    finally:
        for c in cues.values():
            c.off()
        tracker.close()
        while logged < len(tracker.bites):
            log_bite(*tracker.bites[logged])
            logged += 1
        if cam is not None:
            cam.release()
        if args.show:
            cv2.destroyAllWindows()
        mins = (time.time() - started) / 60
        total = sum(s for _, s in tracker.bites)
        print(f"\n{len(tracker.bites)} bites in {mins:.0f} min ({total:.0f} s at the mouth). Log: {LOG}")


if __name__ == "__main__":
    main()
