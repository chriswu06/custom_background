#!/bin/bash
# Builds build/Underlay.app for this Mac, or with --universal for Macs with Apple silicon and Intel.
# A build for this Mac is signed with the certificate "Underlay Local Signing" if the Keychain has it, so that macOS
# keeps the permissions given to the build before. Nobody else's Mac knows that certificate, so --universal leaves it out.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS=()
[ "${1:-}" = "--universal" ] && ARCHS=(--arch arm64 --arch x86_64)
# The packages are public, so no password is needed from the Keychain.
BUILD=(swift build -c release --product Underlay --disable-keychain ${ARCHS[@]+"${ARCHS[@]}"})
"${BUILD[@]}"
BIN="$("${BUILD[@]}" --show-bin-path)/Underlay"

APP=build/Underlay.app
CONTENTS=$APP/Contents
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"
cp "$BIN" "$CONTENTS/MacOS/Underlay"
cp Sources/Underlay/Support/Info.plist "$CONTENTS/Info.plist"
cp LICENSE THIRD_PARTY_LICENSES.md "$CONTENTS/Resources/"
# Updates compare this number, so it has to grow with every release.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD 2>/dev/null || echo 1)" "$CONTENTS/Info.plist"

# Sparkle's helpers for sandboxed apps are left out, as Underlay isn't one.
SPARKLE=$CONTENTS/Frameworks/Sparkle.framework
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$SPARKLE"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/Headers" "$SPARKLE/PrivateHeaders" "$SPARKLE/Modules" \
    "$SPARKLE/Versions/B/Headers" "$SPARKLE/Versions/B/PrivateHeaders" "$SPARKLE/Versions/B/Modules"
install_name_tool -add_rpath @executable_path/../Frameworks "$CONTENTS/MacOS/Underlay" 2>/dev/null

IDENTITY=-
if [ "${1:-}" != "--universal" ]; then
    # By its hash: it isn't a trusted certificate, and its name could be given twice.
    LOCAL=$(security find-identity -p codesigning | awk '/"Underlay Local Signing"/ && !found { print $2; found = 1 }')
    IDENTITY=${LOCAL:--}
fi
# From the inside out.
for part in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE" "$APP"; do
    # With the hardened runtime no other program can load its code into Underlay and use the permissions given to it.
    OPTIONS=(--options runtime)
    [ "$part" = "$APP" ] && OPTIONS+=(--entitlements scripts/Underlay.entitlements)
    OUTPUT=$(codesign --force --timestamp=none "${OPTIONS[@]}" --sign "$IDENTITY" "$part" 2>&1) || { echo "$OUTPUT" >&2; exit 1; }
done
codesign --verify --deep --strict "$APP"
echo "$PWD/$APP"
