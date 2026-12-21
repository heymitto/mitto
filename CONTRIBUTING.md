# Contributing

Bug reports, ideas, marks of wrong sounds and misses, and code are all welcome. Start with an [issue](https://github.com/heymitto/mitto/issues/new/choose), so we can agree on the change before you build it.

- **Code** is GPL-3.0 ([LICENSE](LICENSE)). By sending a change, you agree that it is shared under that license, and that the project's owner may also offer it under other terms, for example in a future paid version. You keep the copyright on your change.
- **Tests:** `.venv/bin/python -m pytest -q` must pass. A change to detection should come with a mark (`marks/`) that shows the problem and passes after the fix (see `marks.py`).
- **AI agents are fine.** You remain responsible for the change: say what you actually reproduced and what you only read in the code, and read the diff yourself before you send it.
- **Privacy is a feature.** A change must never save or send a camera picture, a keystroke or an app name.

## Build it yourself

1. `uv venv && uv pip install -r requirements.txt` (Python 3.13).
2. The Mac app: `cd app && xcodegen generate && xcodebuild -scheme NailGuard build`.
3. A packed app with Python inside: `tools/pack.sh`; a signed and notarized download: `tools/pack.sh --download`, then `tools/notarize.sh` (needs your own Developer ID and App Store Connect API key).

## Developer notes

The notes below describe how the guard works, and how it runs straight from this folder on the developer's Mac.


Watches the Mac camera. When a fingertip stays at your mouth for 0.5 s, a cue grows out of the top of the screen; 3 s later the Mac beeps, and keeps beeping every second until the hand leaves. Settings › Sound & cue can make it cue only or sound only (sound only beeps at 0.5 s). Nothing is saved or sent; only times go to `bites.csv`.

- Start: `./run.sh` (no window). Stop: Ctrl+C, it prints how many bites. (At login it runs by itself: see below.)
- Tune with the window: `./run.sh --show` (green box = mouth zone, red = hit, q quits).
- Too many false alerts: `--margin 0.07` or `--hold 1`. Misses: `--margin 0.13`.
- Less CPU: `--fps 4`. Other sound: `--sound /System/Library/Sounds/Funk.aiff`.
- Tests: `.venv/bin/python -m pytest -q`. Packages: `requirements.txt`.

## Starts at login

`~/Library/LaunchAgents/com.orbendavid.nail-guard-key.plist` runs the menu bar app `apps/Mitto.app` (source `app/`). It holds the shortcuts, starts the guard (`run.sh`) as its own child, and starts it again 30 s after it stops. macOS gives the camera to this app. If the app stops, the guard stops too. Log: `~/Library/Logs/nail-guard.log`.

- Stop now: `launchctl bootout gui/$(id -u)/com.orbendavid.nail-guard-key`
- Start again: `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.orbendavid.nail-guard-key.plist`
- Turn off for good: stop it, then delete the plist.
- The menu bar app is `app/` (xcodegen): `cd app && xcodegen generate && xcodebuild -scheme NailGuard -allowProvisioningUpdates build`, then copy the built Mitto.app to `apps/` and `launchctl kickstart -k gui/$(id -u)/com.orbendavid.nail-guard-key`. `NAILGUARD_PREVIEW=light|dark` opens its screens without the guard.

Until 2026-12-09 an AppleScript wrapper started the guard (removed 12-13). It kept the Mac from sleeping for as long as the guard ran.

The folder lives in `~/nail-guard`, not `~/Documents`: macOS blocks login agents from reading Documents.

## The packed app (for a Mac that has never seen this folder)

`tools/pack.sh` builds `build/Mitto.app` with the guard, its own Python (uv's standalone 3.13), the packages and the models inside, every part signed, and checks that the packed guard runs its three models with nothing from this folder. Your settings, counts and keys then live in `~/Library/Application Support/Mitto` (the guard gets the folder as `NAILGUARD_HOME`), and the app is its own login item (System Settings › General › Login Items) instead of a launch agent. Run from this folder, everything stays as above.

- For a download: `tools/pack.sh --download` (Xcode signs every part with your Developer ID), then `tools/notarize.sh` with `ASC_KEY`, `ASC_KEY_ID`, `ASC_ISSUER` (an App Store Connect API key) makes the notarized `build/Mitto.dmg`.
- Apple silicon only (the Python and packages are arm64). Not packed yet: the Bluetooth helper and pairing, the iPhone setup page.

## Pause

Control-Option-Command-N pauses (camera off, the menu bar camera icon goes away) and resumes. The menu bar app (login agent `com.orbendavid.nail-guard-key`) adds or removes the file `paused`; the guard checks for it twice a second. A pause stays on across restarts until you press the keys again.

## Posture

Sit straight, press Control-Option-Command-P: a soft tick means your posture is saved (`posture.json`). After that, 10 s with your head sunk lower than a quarter of your face width, or your face 15% bigger (leaning in), brings up the cue, and 3 s later the posture sound (Settings › Sound & cue), again every 30 s while it lasts. Press the keys again any time to save a new straight posture.

## Not a bite

- Drinking: when a fingertip is at the mouth, a cup detector (`models/efficientdet_lite0.tflite`) looks for a cup, mug, bottle or glass at the mouth; if it finds one, touches there are ignored for 3 s.
- Nose and sips: the zone is the lower lip only (it starts just below the middle of the mouth). In a labeled session (the Mac speaks each move) bites sat there; nose scratches and sips sat higher. `nose_session.py` records a new one: every finger, nose moves, sips.

## Camera off by itself

The camera turns off while every screen is asleep, the screen is locked, or the screen saver runs, and comes back when you return (`mac.py`, asked every 2 s). The log says why: `Camera off 14:02: screen locked.` If the camera stops sending frames (lid closed, after sleep), the guard lets go and tries again every 5 s. While any app uses the microphone (a call, dictation), no sound plays.

## iPhone tells the Mac

When one of your chosen apps opens or closes, an iPhone automation tells the Mac (`iphone.py`, port 8765). Only "open" or "closed" is sent, never which app; the log never names the app. While an app is open, you are at the desk and your hands have been off the Mac for 1 s, the phone sound plays at once (cue and sound together).

- At home: over Wi-Fi to `nailguard.local`. Only networks you marked as home are heard.
- Away: the Mitto iPhone app (`ble_link/ios`) sends over Bluetooth to the Mac's helper (`ble_link/mac`, login agent `dev.nailguard.ble`). Each Bluetooth message is signed with this Mac's key (`ble_key`); the app gets the key in the Mac's answer to a home Wi-Fi message, so it must send once at home first.
- Safari: the app's Safari extension (`ble_link/ios/Safari`) does the same for instagram.com, tiktok.com, youtube.com, x.com, reddit.com and facebook.com while one is on screen. Turn it on once in iPhone Settings › Apps › Safari › Extensions › Mitto, and allow it on those sites. It learns the Mac's key from its own first message at home.
- Locking the iPhone ends the phone sound within seconds, once `ble_pair.py` has paired it.

Set up an iPhone without the app: `.venv/bin/python iphone.py setup` opens a page with two QR codes (iCloud links to the two ready-made shortcuts in `shortcuts/`, listed in `shortcut_links.json`). New shortcut files: `iphone.py export`, then add each in Shortcuts, Share › Copy iCloud Link, and put the links in `shortcut_links.json` (`open`, `closed`; `allowed_open`, `allowed_closed` add codes 3 and 4 for Strict mode, optional).

Opens minus closes is counted, so an app switch in either order stays open. An open with no close stops counting after 20 min, and the state starts closed whenever the camera comes back after sleep, lock or screen off. While an app is open, a face seen in the last 60 s still counts as you at the desk (phone in the lap, sitting close).
