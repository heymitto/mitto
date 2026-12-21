"""Fetches the iPhone app icons for the app lists in app/Sources/Connect.swift (Or 12-16: icons on the apps, like
ScreenZen / AppBlock) from Apple's public App Store lookup, once, into app/Icons/<bundle id>.png at 64 px.
Run again only when the lists change. Apps the lookup doesn't know (Apple's own) fall back at run time to this
Mac's app of the same name, then to a letter (AppIcon in Connect.swift)."""
import json
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
OUT = HERE / "app/Icons"


def ids():
    src = (HERE / "app/Sources/Connect.swift").read_text()
    return sorted(set(re.findall(r'\("([\w.]+)", "[^"]+"\)', src)))


def main():
    OUT.mkdir(exist_ok=True)
    missing = []
    for bid in ids():
        dest = OUT / f"{bid}.png"
        if dest.exists():
            continue
        with urllib.request.urlopen(f"https://itunes.apple.com/lookup?bundleId={bid}&country=us", timeout=15) as r:
            found = json.load(r).get("results", [])
        art = found[0].get("artworkUrl512") or found[0].get("artworkUrl100") if found else None
        if not art:
            missing.append(bid)
            continue
        raw = OUT / f"{bid}.download"
        with urllib.request.urlopen(art, timeout=15) as r:
            raw.write_bytes(r.read())
        # sips re-encodes, so only a real image becomes a .png here
        subprocess.run(["sips", "-s", "format", "png", "-z", "64", "64", str(raw), "--out", str(dest)],
                       check=True, capture_output=True)
        raw.unlink()
    print(f"{len(list(OUT.glob('*.png')))} icons; not in the App Store lookup: {', '.join(missing) or 'none'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
