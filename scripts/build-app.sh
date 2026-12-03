#!/bin/bash
# Builds build/VibeAlive.app from the Swift package.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/VibeAlive"
APP=build/VibeAlive.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/VibeAlive"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign -s - --force "$APP"
echo "Built $APP"
