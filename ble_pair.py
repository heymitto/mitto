"""Pair your iPhone with the Bluetooth lock check (2 minutes). The Mac says "unlock" and "lock" twice; the device
whose screen goes on and off with the prompts is yours. Only a short hash of it is saved, to ble_phone; never an
address, a name, or any other device. The receiver (dev.nailguard.ble) then tells the guard when your iPhone's
screen is off, which ends the phone sound within a few seconds.

Run:  .venv/bin/python ble_pair.py
"""
import collections
import csv
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROBE = HERE / "hotkey" / "BLEProbe.app"
OUT = HERE / "ble_phone"
STEPS = [("unlock", 15, "Unlock your iPhone and keep it open."),
         ("lock", 15, "Lock it now."),
         ("unlock", 15, "Unlock it again."),
         ("lock", 15, "Lock it again. Done in a moment.")]
SETTLE = 6  # seconds after a prompt before it counts: the status follows the screen in about 4.4 s


def screen_on(status):
    """Nearby Info status byte: 0x40 set = screen on (pilot 12-10: locked 3d, lock screen lit 79, in use 75)."""
    return bool(int(status, 16) & 0x40)


def pick_phone(rows, marks):
    """The device whose screen state follows every prompt, or None. Signal strength is not used: a neighbour's
    phone can be nearer than yours."""
    seen = collections.defaultdict(lambda: collections.defaultdict(list))
    for r in rows:
        if r["type"] != "10":
            continue
        t = float(r["t"])
        for i, (name, a, b) in enumerate(marks):
            if a + SETTLE <= t < b:
                seen[r["device"]][i].append(screen_on(r["status"]))
    fits = []
    for dev, steps in seen.items():
        if len(steps) < len(marks):
            continue
        share = [sum(v) / len(v) if marks[i][0] == "unlock" else 1 - sum(v) / len(v) for i, v in steps.items()]
        if min(share) >= 0.8:
            fits.append((min(share), dev))
    return max(fits)[1] if len(fits) == 1 or (fits and sorted(fits)[-1][0] > sorted(fits)[-2][0]) else None


def say(text):
    print(text, flush=True)
    subprocess.run(["say", text], check=False, timeout=30)


def main():
    if not PROBE.exists():
        sys.exit(f"Missing {PROBE}.")
    tmp = HERE / "sessions" / f"pair-{time.strftime('%Y%m%d-%H%M%S')}.csv"
    tmp.parent.mkdir(exist_ok=True)
    total = sum(s for _, s, _ in STEPS) + 8
    probe = subprocess.Popen(["open", "-W", "-n", str(PROBE), "--args", str(tmp), str(total)])
    time.sleep(3)
    marks = []
    say("Bluetooth pairing. Hold your iPhone near the Mac.")
    for name, secs, line in STEPS:
        a = time.time()
        say(line)
        time.sleep(max(0, secs - (time.time() - a)))
        marks.append((name, a, time.time()))
    probe.wait(timeout=60)
    rows = list(csv.DictReader(open(tmp)))
    tmp.unlink()  # every other device's numbers go with it
    phone = pick_phone(rows, marks)
    if not phone:
        say("I could not tell which phone is yours. Run it again, closer to the Mac.")
        sys.exit(1)
    OUT.write_text(phone + "\n")
    subprocess.run(["launchctl", "kickstart", "-k", f"gui/{subprocess.check_output(['id', '-u'], text=True).strip()}/dev.nailguard.ble"],
                   check=False, timeout=10)
    say("Paired. Locking your iPhone now ends the phone sound.")


if __name__ == "__main__":
    main()
