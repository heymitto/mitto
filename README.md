<p align="center">
  <img src="app/Assets.xcassets/AppIcon.appiconset/icon-256@1x.png" width="128" alt="Mitto icon: a sly creature peeking up from the bottom edge">
</p>

<h1 align="center">Mitto</h1>

<p align="center">
  A gentle nudge from your Mac the moment your fingers reach your mouth.<br>
  Free. The camera picture never leaves your Mac.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#what-it-notices">What it notices</a> ·
  <a href="PRIVACY.md">Privacy</a> ·
  <a href="SUPPORT.md">Support</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="mailto:info@heymitto.com">Contact</a>
</p>

<p align="center">
  <a href="https://github.com/heymitto/mitto/releases"><img src="https://img.shields.io/github/v/release/heymitto/mitto?label=release&include_prereleases" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-black" alt="macOS 15 and newer, Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License GPL 3.0"></a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/heymitto"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" width="180" alt="Buy Me a Coffee"></a>
</p>

Nail biting, nose picking and touching your face mostly happen when you aren't paying attention: while you read, think or watch. Mitto watches through your Mac's camera. When your hand stays at your mouth, a soft glow grows from the top of the screen. If the hand stays, a sound plays until it leaves. You notice the habit in the moment, which is the part you can't do alone.

## What it notices

- **Mouth.** Fingertips at your mouth: biting nails, skin or cuticles. A cup at your lips doesn't count.
- **Nose.** A finger at your nose.
- **Face.** A hand resting on your cheeks, chin or forehead.
- **Posture.** Sinking low or leaning in, compared with how you sit when you save your straight posture.

Each habit has its own switch and its own timing. Pause it any time from the menu bar: 15 minutes, an hour, until tomorrow, or until you resume. The camera is off while it is paused, while the screen is locked or asleep, and while the screen saver runs. While you're on a call, it stays silent.

## Install

1. Download `Mitto.dmg` from the [latest release](https://github.com/heymitto/mitto/releases/latest).
2. Open it and drag Mitto into Applications.
3. Open it and allow the camera when macOS asks.

It is signed with an Apple Developer ID and checked by Apple (notarized), so macOS opens it without warnings. It starts by itself when you log in; you can turn that off in its General settings.

**You need:** a Mac with Apple silicon (M1 or later), macOS 15 or later, and a camera. The download is about 160 MB, because the face and hand models and the Python that runs them are inside the app.

## Private by default

- The camera picture is read on your Mac, frame by frame, and is never saved or sent anywhere.
- It keeps only the times it caught a habit, your settings and your saved posture, in a folder on your Mac.
- There are no ads, no account, no analytics and no tracking.
- If you use iCloud, your settings and today's counts sync between your own devices through your private iCloud.

The full details, including what each file holds, are in [PRIVACY.md](PRIVACY.md), and every macOS permission is explained in [PERMISSIONS.md](PERMISSIONS.md).

## It is a test

This is an early public test. It doesn't catch everything yet, and sometimes it sounds when you did nothing. If that happens, two keyboard shortcuts let you mark the moment (it was wrong, or it missed one), and the next version learns from such marks. Mitto helps you notice a habit. It is not a medical device and not a treatment; see the [terms](TERMS.md).

## Remove it

Hold Quit in its menu, then drag Mitto from Applications to the Trash. To remove your data as well, delete `~/Library/Application Support/Mitto`.

## Help and feedback

- Questions and problems: [SUPPORT.md](SUPPORT.md), or write to [info@heymitto.com](mailto:info@heymitto.com).
- Bugs and ideas: [open an issue](https://github.com/heymitto/mitto/issues/new/choose).
- Security problems: see [SECURITY.md](SECURITY.md); please don't post them in public.
- Building it yourself, or helping: [CONTRIBUTING.md](CONTRIBUTING.md).

## Supporting it

Mitto is free and open source. If it helps you, you can [buy me a coffee](https://buymeacoffee.com/heymitto). Giving is entirely optional: everyone gets the same app and the same updates. A ⭐ on this page also helps other people find it.

## License

GNU General Public License, version 3. See [LICENSE](LICENSE). "Mitto" and its icon are not covered by the license; see [TRADEMARKS.md](TRADEMARKS.md).
