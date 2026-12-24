# Privacy

Last updated: 23 December 2026.

Mitto is built so that what the camera sees stays on your Mac. This page covers what the app reads, what it keeps, and what, if anything, leaves your Mac.

## The camera

- The app reads the camera picture on your Mac, one frame at a time, to find your face and hands.
- A picture is never saved to disk, never sent anywhere and never shown to anyone. Once a frame has been measured, it is gone.
- The camera is off while the app is paused, while the screen is locked or asleep, and while the screen saver runs.

## What it keeps on your Mac

Everything below sits in `~/Library/Application Support/Mitto`. You can open, copy or delete that folder at any time.

| File | What it holds |
|---|---|
| `bites.csv` | The date, time and habit of each catch (for example "Mouth, 14:02"). This is what the counts in the menu come from. |
| `settings.json` | Your choices in Settings. |
| `posture.json` | Two numbers from the moment you saved your straight posture: how high your eyes were and how wide your face looked. No picture. |
| `marks/` | Only if you press a mark shortcut: about 60 seconds of numbers per frame (whether a face was seen, how far your fingertips were from your mouth, which sounds played). Never pictures, never key presses, never app names. |
| `home_networks.json` | Only if you link an iPhone: scrambled (hashed) labels of the Wi-Fi networks you marked as home, so the link works only there. |
| `ble_key` | Only if you link an iPhone: a random key that lets your iPhone prove its messages are really from it. |

The app also writes a log at `~/Library/Logs/nail-guard.log`, listing when it started, when the camera turned on or off and why, and errors. The log never names apps, never holds pictures and never holds keystrokes.

## What leaves your Mac

- **Nothing, by default.** The app has no account, no ads, no analytics, no crash reporting and no tracking of any kind.
- **iCloud, if you use it.** If you are signed in to iCloud, your settings and today's counts sync between your own devices through your private iCloud database. Apple stores that data under your Apple Account. The developer cannot see it.
- **The iPhone link, if you set it up.** Your iPhone tells your Mac only "open" or "closed" when one of the apps you chose opens or closes. It never says which app. The message goes over your home Wi-Fi or Bluetooth, directly to your Mac.
- **Links you press.** The email, GitHub and Buy Me a Coffee buttons open your own mail app or browser. Nothing is sent until you send it.

## The website demo

heymitto.com lets you try Mitto with your browser's camera. The picture is read inside that browser tab and is never sent or saved. The demo itself is Google's MediaPipe, which your browser downloads from jsDelivr and Google when you turn the camera on, so those two see a normal download request (your IP address and browser). Leave the tab and the camera turns off.

## Your choices

- Turn any habit off, or pause the app, from the menu bar.
- Delete the folder above to erase everything the app kept.
- "Reset" in General restores the default settings.

## Children

The app is not aimed at children under 13 and collects nothing about anyone, of any age.

## Changes

If this page changes, the change appears in [CHANGELOG.md](CHANGELOG.md) and in the history of this file.

## Contact

[info@heymitto.com](mailto:info@heymitto.com)
