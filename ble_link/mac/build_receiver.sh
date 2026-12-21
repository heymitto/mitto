#!/bin/zsh
# Builds the Bluetooth receiver into apps/BLEReceiver.app and restarts its login agent (dev.nailguard.ble).
# Signed with your Apple Development identity, so macOS keeps its Bluetooth permission across rebuilds.
set -e
cd "${0:A:h}/../.."
APP=apps/BLEReceiver.app
swiftc -O ble_link/mac/main.swift ble_link/BLEMessage.swift -o $APP/Contents/MacOS/BLEReceiver
ID=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign --force --sign "$ID" --identifier local.nailguard.blereceiver $APP
launchctl kickstart -k gui/$(id -u)/dev.nailguard.ble
