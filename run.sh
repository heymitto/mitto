#!/bin/zsh -f
# -f: none of your shell's startup files run here, and Python gets -E -s (below): nothing set for your login
# session (PYTHONPATH, a user site folder, ~/.zshenv) can put other code into the process that holds the camera.
# Starts Mitto (the camera guard). Extra flags pass through, e.g. ./run.sh --show
cd "${0:A:h}"
# The packed app sets NAILGUARD_PYTHON (its own Python) and NAILGUARD_HOME (your data folder); here: .venv and this folder.
# The beep. Any .aiff/.wav/.mp3/.m4a works, also your own recording. Built-in: ls /System/Library/Sounds
SOUND=/System/Library/Sounds/Funk.aiff
# The sound when you have slouched for 10 s (save your straight posture first: Control-Option-Command-P).
POSTURE_SOUND=/System/Library/Sounds/Submarine.aiff
# The sound when a phone app is open and your hands are off the Mac; it repeats every second.
PHONE_SOUND=/System/Library/Sounds/Sosumi.aiff
# When it starts: hands off the Mac this long, then the phone this long (Or 12-11: "beep immediately": 1 s + 0; default 2 + 3).
PHONE_TIMING=(--phone-hands-off 1 --phone-hold 0)
# What counts as phone use: apps = one of the apps chosen in the iPhone shortcut is open;
# unlocked = any unlocked iPhone screen (Bluetooth; also beeps for checking the time or a call).
PHONE_TIMING+=(--phone-mode apps)
export GLOG_minloglevel=2 TF_CPP_MIN_LOG_LEVEL=3
exec "${NAILGUARD_PYTHON:-.venv/bin/python}" -E -s -B -u nail_guard.py --sound "$SOUND" --posture-sound "$POSTURE_SOUND" --phone-sound "$PHONE_SOUND" "${PHONE_TIMING[@]}" "$@" 2> >(grep -v -E "^(W0000|I0000|INFO:|WARNING: All log|=== Source|\./third_party)" >&2)
