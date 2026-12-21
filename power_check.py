"""Power check: what the guard costs in watts, on battery. About 45 minutes.

Three states in turn, 5 minutes each, three rounds:
  on      the guard as it runs every day
  camera  camera on, no models (the file camera_only)
  paused  camera off (the file paused)
Every 5 s it reads the battery's current and voltage from macOS (no password) and the processor time of the
guard and of the camera service (cameracaptured). The first 30 s of each block are left out (settling).

Before you start: on battery, other programs closed, brightness as you use it, sit at the Mac as you work
(reading is fine). The screen is kept awake for the whole run. Ctrl+C stops it and puts everything back.
  .venv/bin/python power_check.py
"""
import os
import plistlib
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
FLAGS = {"on": None, "camera": HERE / "camera_only", "paused": HERE / "paused"}
BLOCK, SETTLE, EVERY, ROUNDS = 300, 30, 5, 3


def signed(n):
    """macOS reports battery current as an unsigned 64-bit number; draining is negative."""
    return n - (1 << 64) if n >= 1 << 63 else n


def watts(amperage_ma, voltage_mv):
    """Power drawn from the battery, in watts (positive while it drains)."""
    return -signed(amperage_ma) * voltage_mv / 1e6


def cpu_seconds(text):
    """ps time ("1:23.45" or "1:02:03.45") to seconds."""
    parts = [float(p) for p in text.strip().replace("-", ":").split(":")]
    total = 0.0
    for p in parts:
        total = total * 60 + p
    return total


def verdict(a, b):
    """Is the difference between two states' block averages larger than the spread inside them?"""
    gap = statistics.mean(a) - statistics.mean(b)
    spread = max(max(a) - min(a), max(b) - min(b))
    return gap, abs(gap) > spread


def battery():
    out = subprocess.run(["ioreg", "-rn", "AppleSmartBattery", "-a"], capture_output=True, check=True).stdout
    d = plistlib.loads(out)[0]
    return d["ExternalConnected"], watts(d["InstantAmperage"], d["Voltage"])


def pid_of(*args):
    out = subprocess.run(["pgrep", *args], capture_output=True, text=True).stdout.split()
    return out[0] if out else None


def cpu(pid):
    out = subprocess.run(["ps", "-o", "time=", "-p", pid], capture_output=True, text=True).stdout
    return cpu_seconds(out) if out.strip() else None


def set_state(state):
    for name, flag in FLAGS.items():
        if flag is not None:
            if name == state:
                flag.touch()
            elif flag.exists():
                flag.unlink()


def main():
    plugged, _ = battery()
    if plugged:
        sys.exit("On power. Unplug the charger first: the battery reading means nothing while charging.")
    guard = pid_of("-f", "nail_guard.py")
    if guard is None:
        sys.exit("The guard is not running.")
    was_paused = FLAGS["paused"].exists()
    awake = subprocess.Popen(["caffeinate", "-d", "-w", str(os.getpid())])
    blocks = {s: [] for s in FLAGS}
    cpu_use = {s: {"guard": [], "camera service": []} for s in FLAGS}
    try:
        for r in range(ROUNDS):
            for state in FLAGS:
                set_state(state)
                print(f"Round {r + 1} of {ROUNDS}: {state} for {BLOCK // 60} min.", flush=True)
                time.sleep(SETTLE)
                cam = pid_of("-x", "cameracaptured")
                start = {"guard": cpu(guard), "camera service": cpu(cam) if cam else None}
                t0, samples = time.time(), []
                while time.time() - t0 < BLOCK - SETTLE:
                    plugged, w = battery()
                    if plugged:
                        sys.exit("The charger was plugged in: stopped, nothing measured from this block.")
                    samples.append(w)
                    time.sleep(EVERY)
                took = time.time() - t0
                blocks[state].append(statistics.mean(samples))
                for name, pid in (("guard", guard), ("camera service", cam)):
                    end = cpu(pid) if pid else None
                    if start[name] is not None and end is not None:
                        cpu_use[state][name].append(100 * (end - start[name]) / took)
                print(f"  {blocks[state][-1]:.2f} W", flush=True)
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        set_state("paused" if was_paused else "on")
        awake.terminate()
    if any(len(v) < 2 for v in blocks.values()):
        print("Too few blocks for a result.")
        return
    print("\nstate    watts (each block)          guard %core  camera service %core")
    for s, v in blocks.items():
        g = statistics.mean(cpu_use[s]["guard"]) if cpu_use[s]["guard"] else float("nan")
        c = statistics.mean(cpu_use[s]["camera service"]) if cpu_use[s]["camera service"] else float("nan")
        print(f"{s:8} {statistics.mean(v):5.2f}  ({', '.join(f'{x:.2f}' for x in v)})   {g:6.1f}       {c:6.1f}")
    for label, a, b in (("camera alone", "camera", "paused"), ("models", "on", "camera"), ("whole guard", "on", "paused")):
        gap, real = verdict(blocks[a], blocks[b])
        print(f"{label:13} {gap:+.2f} W  " + ("(larger than the spread: real)" if real else "(within the spread: no claim)"))


if __name__ == "__main__":
    main()
