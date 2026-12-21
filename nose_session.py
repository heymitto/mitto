"""Spoken session: the Mac says what to do (pick your nose, scratch it, rub under it, bite each finger's nail,
rest your chin, sip, lean on your cheek) and every frame is saved as numbers with that label, so a nose rule can be fitted on real moves.
No pictures are saved. The guard is paused while it runs and resumed after.
  .venv/bin/python nose_session.py nose_labeled.csv
"""
import csv
import subprocess
import sys
import time

import cv2
import numpy as np
import mediapipe as mp

from nail_guard import (DEFAULT_MARGIN, DRINKS, FINGERTIPS, PAUSED, PIP, drink_at_mouth, face_model, face_width,
                        finger_in_zone, hand_model, mouth_zone, nearest_tip, object_model, open_camera)

NOSTRIL_L, NOSTRIL_R, NOSE_TIP, NOSE_BASE = 98, 327, 1, 2
REST = ("rest", "Hands down.", 4)
# Or 12-13: "people can eat all of their fingers": every finger, both hands, each its own rep.
BITES = [("bite", f"Bite your {f} nail{', left hand' if left else ''}.", 6) for f, left in
         [("thumb", 0), ("index finger", 0), ("middle finger", 0), ("ring finger", 0), ("little finger", 0),
          ("thumb", 1), ("index finger", 1), ("little finger", 1)]] \
    + [("bite", f"Bite a nail, {how}.", 6) for how in  # Or 12-13: caught when the wrist hides the finger, missed when not
       ("palm toward the camera", "back of your hand toward the camera", "hand turned to the side", "wrist low, fingers up")]
MOVES = [("pick", "Pick your nose.", 6), BITES[0], ("scratch", "Scratch the side of your nose.", 6), BITES[1],
         ("pick", "Pick your nose again.", 6), BITES[2], ("rub", "Rub under your nose.", 6), BITES[3],
         ("chin", "Rest your chin on your hand.", 6), BITES[4], ("sip", "Take a sip of your drink.", 6),
         ("pick", "Pick your nose, the other side.", 6), BITES[5], ("cheek", "Lean your cheek on your hand.", 6),
         BITES[6], ("scratch", "Scratch the side of your nose.", 6), ("rub", "Rub under your nose.", 6), BITES[7],
         ("chin", "Rest your chin on your hand.", 6), ("sip", "Take a sip of your drink.", 6),
         ("pick", "Pick your nose.", 6), ("cheek", "Lean your cheek on your hand.", 6), BITES[8],
         ("scratch", "Scratch the side of your nose.", 6), BITES[9], ("chin", "Rest your chin on your hand.", 6),
         BITES[10], ("pick", "Pick your nose.", 6), BITES[11]]
PLAN = ([("intro", "The nose test starts in 15 seconds. Sit as you usually do.", 15)]
        + [s for m in MOVES for s in (m, REST)] + [("rest", "Done. Thank you.", 2)])
COLUMNS = ["label", "rep", "t", "face", "hands", "tip", "rx", "ry", "pip_rx", "pip_ry", "tips_near",
           "nostril_w", "tip_to_base", "mouth_hit", "mouth_gap",
           "low_hands", "low_hit", "low_gap", "crop_hands", "crop_hit", "crop_gap", "cup_score", "cup_at_mouth", "prompt"] \
    + [f"h{i}{a}" for i in range(21) for a in "xy"]
LOW = 0.2  # candidate: hand model kept at a lower confidence (today: MediaPipe's default 0.5)


def lower_face(fp, w, h):
    """Pixel box around the mouth and chin, wide enough for a hand at the mouth (candidate 2: hand model on this crop)."""
    fw = face_width(fp) or 1.0
    cx, cy = fp[13][0], fp[13][1]
    x0, x1 = int(max(0, cx - 0.9 * fw)), int(min(w, cx + 0.9 * fw))
    y0, y1 = int(max(0, cy - 0.6 * fw)), int(min(h, cy + 1.0 * fw))
    return x0, y0, x1, y1


def crop_hands(model, rgb, box):
    """Hands found in the crop, mapped back to full-frame pixels."""
    x0, y0, x1, y1 = box
    if x1 - x0 < 32 or y1 - y0 < 32:
        return []
    sub = np.ascontiguousarray(rgb[y0:y1, x0:x1])
    res = model.detect(mp.Image(image_format=mp.ImageFormat.SRGB, data=sub))
    return [[(x0 + p.x * (x1 - x0), y0 + p.y * (y1 - y0)) for p in hand] for hand in res.hand_landmarks]


def hand_shape(fp, hands_px):
    """All 21 points of the hand nearest the mouth, in face widths from the mouth centre (to fit a rule
    on every finger, not only the tip in a box)."""
    fw = face_width(fp) or 1.0
    cx, cy = fp[13]
    if not hands_px:
        return [""] * 42
    hand = min(hands_px, key=lambda hd: min((x - cx) ** 2 + (y - cy) ** 2 for x, y in hd))
    return [f"{v:.3f}" for x, y in hand for v in ((x - cx) / fw, (y - cy) / fw)]


def zone_cols(zone, hands_px, fw):
    near = nearest_tip(zone, hands_px, fw)
    return [len(hands_px), int(finger_in_zone(zone, hands_px)), f"{near[0]:.3f}" if near else ""]


def cup_cols(dets, zone, fw):
    """Best drink score in the frame, and whether a drink the guard would believe (0.2) reaches the mouth."""
    boxes = [(d.bounding_box.origin_x, d.bounding_box.origin_y, d.bounding_box.origin_x + d.bounding_box.width,
              d.bounding_box.origin_y + d.bounding_box.height) for d in dets if d.categories[0].score >= 0.2]
    best = max((d.categories[0].score for d in dets), default=0.0)
    return [f"{best:.3f}", int(drink_at_mouth(zone, fw, boxes))]


def features(fp, hands_px):
    """Nearest fingertip to the nostrils, in face widths from their centre (y grows down)."""
    fw = face_width(fp) or 1.0
    cx = (fp[NOSTRIL_L][0] + fp[NOSTRIL_R][0]) / 2
    cy = (fp[NOSTRIL_L][1] + fp[NOSTRIL_R][1]) / 2
    near, tips_near = None, 0
    for hand in hands_px:
        for tip in FINGERTIPS:
            dx, dy = (hand[tip][0] - cx) / fw, (hand[tip][1] - cy) / fw
            d = (dx * dx + dy * dy) ** 0.5
            tips_near += d < 0.15
            if near is None or d < near[0]:
                near = (d, tip, dx, dy, (hand[PIP[tip]][0] - cx) / fw, (hand[PIP[tip]][1] - cy) / fw)
    shape = [f"{abs(fp[NOSTRIL_R][0] - fp[NOSTRIL_L][0]) / fw:.3f}", f"{(fp[NOSE_BASE][1] - fp[NOSE_TIP][1]) / fw:.3f}"]
    if near is None:
        return ["", "", "", "", "", 0] + shape
    _, tip, dx, dy, px, py = near
    return [tip, f"{dx:.3f}", f"{dy:.3f}", f"{px:.3f}", f"{py:.3f}", tips_near] + shape


def main(out_path):
    face, hands = face_model(blendshapes=False), hand_model()
    low = hand_model(min_hand_detection_confidence=LOW, min_hand_presence_confidence=LOW, min_tracking_confidence=LOW)
    cropped = hand_model(video=False)
    cups = object_model(0.1, DRINKS)  # 0.1, below the guard's 0.2, so near-misses show in the scores too
    was_paused = PAUSED.exists()
    PAUSED.touch()  # the guard lets go of the camera and stays quiet during the bites
    time.sleep(2)
    try:
        cam = open_camera(cv2, 0)
        out = csv.writer(open(out_path, "w", newline="", buffering=1))
        out.writerow(COLUMNS)
        start, reps = time.time(), {}
        for label, line, seconds in PLAN:
            rep = reps[label] = reps.get(label, 0) + 1
            subprocess.Popen(["say", line])
            end = time.time() + seconds
            while time.time() < end:
                t0 = time.time()
                ok, frame = cam.read()
                if not ok:
                    raise SystemExit("Camera stopped sending frames.")
                frame = cv2.flip(frame, 1)
                h, w = frame.shape[:2]
                rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
                ts = int((t0 - start) * 1000)
                f_res = face.detect_for_video(image, ts)
                h_res = hands.detect_for_video(image, ts)
                low_px = [[(p.x * w, p.y * h) for p in hand] for hand in low.detect_for_video(image, ts).hand_landmarks]
                hands_px = [[(p.x * w, p.y * h) for p in hand] for hand in h_res.hand_landmarks]
                row = [label, rep, f"{t0 - start:.2f}", int(bool(f_res.face_landmarks)), len(hands_px)]
                if f_res.face_landmarks:
                    fp = [(p.x * w, p.y * h) for p in f_res.face_landmarks[0]]
                    fw = face_width(fp) or 1.0
                    zone = mouth_zone(fp, DEFAULT_MARGIN)  # today's finger rule, to time it against the prompts
                    row += (features(fp, hands_px) + zone_cols(zone, hands_px, fw)[1:]
                            + zone_cols(zone, low_px, fw) + zone_cols(zone, crop_hands(cropped, rgb, lower_face(fp, w, h)), fw)
                            + cup_cols(cups.detect(image).detections, zone, fw) + [line] + hand_shape(fp, hands_px))
                out.writerow(row)
                time.sleep(max(0.0, 0.125 - (time.time() - t0)))
        cam.release()
        print("saved", out_path)
    finally:
        if not was_paused:
            PAUSED.unlink(missing_ok=True)


if __name__ == "__main__":
    main(sys.argv[1])
