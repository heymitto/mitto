#!/bin/zsh
# After tools/pack.sh --download: Apple checks the app (notarizing, about 5-15 min), the
# ticket is stapled on, and the download is made: build/Mitto.dmg.
# Needs an App Store Connect API key: ASC_KEY (the .p8 file), ASC_KEY_ID, ASC_ISSUER.
set -euo pipefail
ROOT=${0:A:h:h}
APP="$ROOT/build/Mitto.app"
DMG="$ROOT/build/Mitto.dmg"
: ${ASC_KEY:?the .p8 file} ${ASC_KEY_ID:?its key id} ${ASC_ISSUER:?the issuer id}
[[ "$(codesign -dvv "$APP" 2>&1)" == *"Authority=Developer ID Application"* ]] || { echo "Not signed with Developer ID: run tools/pack.sh --download first."; exit 1; }
ZIP=$(mktemp -d)/app.zip
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Sent to Apple for notarizing (about 5-15 min)…"
xcrun notarytool submit "$ZIP" --key "$ASC_KEY" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER" --wait --timeout 60m
xcrun stapler staple "$APP"
spctl --assess --type execute -vv "$APP"
rm -f "$DMG"
STAGE=$(mktemp -d)  # the app beside a link to Applications: drag one onto the other
ditto "$APP" "$STAGE/Mitto.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Mitto" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
rm -rf "$STAGE"
xcrun notarytool submit "$DMG" --key "$ASC_KEY" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER" --wait --timeout 60m
xcrun stapler staple "$DMG"
echo "Download: $DMG ($(du -sh "$DMG" | cut -f1))"
