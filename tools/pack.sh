#!/bin/zsh
# Builds Mitto.app for a Mac that has never seen this folder: the guard, its own Python and packages,
# and the three models go inside the app; every part is signed. Your data then lives in
# ~/Library/Application Support/Mitto (Store.swift `folder`), never inside the app.
#   tools/pack.sh             signs with your Apple Development certificate (runs on this Mac)
#   tools/pack.sh --download  then Xcode's Developer ID export signs every part again, Python included
#                             (your team's Developer ID, Xcode cloud signing); then tools/notarize.sh
# Output: build/Mitto.app
set -euo pipefail
ROOT=${0:A:h:h}
mkdir -p "$ROOT/build"
DOWNLOAD=${1:-}
ID="Apple Development"
NAME="Mitto"
PY=$("$ROOT/.venv/bin/python" -c 'import sys; print(sys.base_prefix)')  # uv's standalone Python: it runs from any folder
SITE="$ROOT/.venv/lib/python3.13/site-packages"
OUT="$ROOT/build"

echo "Building the app (about a minute)…"
cd "$ROOT/app"
xcodegen generate --quiet
xcodebuild -scheme NailGuard -configuration Release -allowProvisioningUpdates -quiet build
BUILT=$(xcodebuild -scheme NailGuard -configuration Release -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')
APP="$OUT/$NAME.app"
rm -rf "$APP"
mkdir -p "$OUT"
ditto "$BUILT/$NAME.app" "$APP"
RES="$APP/Contents/Resources"

echo "Copying Python and the guard…"
# Python without what the guard never uses: its own tests, the Tk window kit, headers.
rsync -a --exclude 'lib/python3.13/test/' --exclude 'lib/python3.13/idlelib/' --exclude 'lib/python3.13/tkinter/' \
  --exclude 'lib/python3.13/turtledemo/' --exclude 'lib/python3.13/ensurepip/' --exclude 'lib/python3.13/site-packages/' \
  --exclude 'lib/tcl*' --exclude 'lib/tk*' --exclude 'lib/itcl*' --exclude 'lib/thread*' --exclude 'lib/libtcl*' \
  --exclude 'lib/python3.13/lib-dynload/_tkinter*' --exclude 'include/' --exclude 'share/' --exclude 'lib/pkgconfig/' \
  --exclude '__pycache__/' "$PY/" "$RES/python/"
# Packages without the test runner. matplotlib and fontTools stay: mediapipe imports them at start (pack 12-20).
rsync -a --exclude '__pycache__/' --exclude 'pytest*' --exclude '_pytest/' --exclude 'pluggy*' --exclude 'iniconfig*' \
  --exclude 'pygments*' --exclude 'pip/' --exclude 'pip-*' \
  --exclude '_virtualenv*' \
  "$SITE/" "$RES/python/lib/python3.13/site-packages/"
mkdir -p "$RES/guard"
cp "$ROOT"/{nail_guard.py,iphone.py,mac.py,marks.py,run.sh,shortcut_links.json} "$RES/guard/"
ditto "$ROOT/models" "$RES/guard/models"
# Compiled once here: the app never writes inside itself (NAILGUARD runs with PYTHONDONTWRITEBYTECODE).
"$RES/python/bin/python3" -m compileall -q -j 0 "$RES/python/lib/python3.13" "$RES/guard" >/dev/null || true

echo "Checking the packed guard starts with nothing from this folder…"
CHECK=$(mktemp -d)
env -i HOME="$CHECK" PATH=/usr/bin:/bin NAILGUARD_HOME="$CHECK" PYTHONDONTWRITEBYTECODE=1 \
  "$RES/python/bin/python3" -I -c "
import sys; sys.path.insert(0, '$RES/guard')
import numpy as np, mediapipe as mp, cv2
import nail_guard, iphone, mac, marks
img = mp.Image(image_format=mp.ImageFormat.SRGB, data=np.zeros((480, 640, 3), np.uint8))
nail_guard.face_model().detect_for_video(img, 0); nail_guard.hand_model().detect_for_video(img, 0)
nail_guard.object_model(0.2, nail_guard.DRINKS).detect(img)
assert str(nail_guard.DATA) == '$CHECK' and str(iphone.KEY_FILE).startswith('$CHECK'), 'data folder'
outside = sorted({m.__file__ for m in list(sys.modules.values()) if getattr(m, '__file__', None) and not m.__file__.startswith('$RES')})
assert not outside, f'loaded from outside the app: {outside[:3]}'
print('ok: three models ran,', mac.input_idle() >= 0 and 'macOS calls work')
"
rm -rf "$CHECK"

echo "Signing every part (a few minutes)…"
TS=(--timestamp=none)
find "$RES/python" -type f \( -name '*.so' -o -name '*.dylib' \) -print0 | xargs -0 -n 50 -P 4 \
  codesign --force --options runtime "${TS[@]}" --sign "$ID" 2>&1 | grep -v "replacing existing signature" || true
codesign --force --options runtime "${TS[@]}" --entitlements "$ROOT/tools/python.entitlements" --sign "$ID" \
  "$RES/python/bin/python3.13"
codesign --force --options runtime "${TS[@]}" --preserve-metadata=entitlements,requirements,flags --sign "$ID" "$APP"
codesign --verify --deep --strict "$APP"
echo "Packed: $APP ($(du -sh "$APP" | cut -f1))"

[[ "$DOWNLOAD" == --download ]] || exit 0
echo "Developer ID export (a few minutes)…"
# Measured 12-20: the export re-signs every Mach-O in Resources with Developer ID and the hardened runtime, and keeps
# Python's camera entitlement; codesign alone cannot, as the Developer ID certificate lives in Xcode's cloud signing.
cd "$ROOT/app"
rm -rf "$OUT/NailGuard.xcarchive" "$OUT/export"
xcodebuild -scheme NailGuard -configuration Release -archivePath "$OUT/NailGuard.xcarchive" -allowProvisioningUpdates -quiet archive
INNER="$OUT/NailGuard.xcarchive/Products/Applications/$NAME.app/Contents/Resources"
ditto "$RES/python" "$INNER/python"
ditto "$RES/guard" "$INNER/guard"
/usr/libexec/PlistBuddy -c "Add :method string developer-id" -c "Add :signingStyle string automatic" \
  -c "Add :teamID string QAM2ST2PHQ" "$OUT/export.plist" >/dev/null
xcodebuild -exportArchive -archivePath "$OUT/NailGuard.xcarchive" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/export.plist" -allowProvisioningUpdates -quiet
rm -rf "$APP" "$OUT/export.plist" "$OUT/NailGuard.xcarchive"
mv "$OUT/export/$NAME.app" "$APP"
rm -rf "$OUT/export"
codesign --verify --deep --strict "$APP"
codesign -dvv "$APP" 2>&1 | grep "^Authority=Developer ID Application"
echo "Ready to notarize: $APP"
