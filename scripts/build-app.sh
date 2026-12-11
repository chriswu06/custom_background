#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Underlay
BIN="$(swift build -c release --product Underlay --show-bin-path)/Underlay"

APP=build/Underlay.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Underlay"
cp Sources/Underlay/Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "$PWD/$APP"
