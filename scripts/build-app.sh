#!/bin/bash
# Builds build/Underlay.app for this Mac, or with --universal for Macs with Apple silicon and Intel.
# A build for this Mac is signed with the certificate "Underlay Local Signing" if the Keychain has it, so that macOS
# keeps the permissions given to the build before. Nobody else's Mac knows that certificate, so --universal leaves it out.
# A copy for trying something, next to the running app: APP=/some/folder/Underlay.app scripts/build-app.sh
# It never gets the certificate, as it would get the permissions with it.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS=()
[ "${1:-}" = "--universal" ] && ARCHS=(--arch arm64 --arch x86_64)
# The packages are public, so no password is needed from the Keychain.
BUILD=(swift build -c release --product Underlay --disable-keychain ${ARCHS[@]+"${ARCHS[@]}"})
"${BUILD[@]}"
BIN="$("${BUILD[@]}" --show-bin-path)/Underlay"

# The terminal's shell must not have Underlay's permissions. See Sources/OwnResponsibility.
# Not through a pipe: grep stops at the first match, nm then fails, and with pipefail that would count as "not found".
UNDEFINED=$(nm -u "$BIN")
if grep -qx _execve <<< "$UNDEFINED"; then
    echo "SwiftTerm starts programs with the permissions of Underlay: its execve doesn't arrive in OwnResponsibility.c." >&2
    exit 1
fi

MAIN=build/Underlay.app
APP=${APP:-$MAIN}
CONTENTS=$APP/Contents
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"
cp "$BIN" "$CONTENTS/MacOS/Underlay"
cp Sources/Underlay/Support/Info.plist "$CONTENTS/Info.plist"
cp LICENSE THIRD_PARTY_LICENSES.md "$CONTENTS/Resources/"
# Clay, made with `iconutil -c icns Assets/Clay/icons/app-icon/AppIcon.iconset -o Sources/Underlay/Support/AppIcon.icns`.
cp Sources/Underlay/Support/AppIcon.icns "$CONTENTS/Resources/"
# Clay: his still pictures, his menu bar glyphs and, once there is one, his animation. See Sources/Underlay/Clay.
mkdir -p "$CONTENTS/Resources/Clay"
cp -R Assets/Clay/still Assets/Clay/menubar "$CONTENTS/Resources/Clay/"
# His round face, for notifications that have no picture of their own. See Sources/Underlay/Notifications/ClayFace.swift.
cp Assets/Clay/icons/notification/clay-face-256.png "$CONTENTS/Resources/Clay/face.png"
if [ -f Assets/Clay/rive/clay.riv ]; then cp Assets/Clay/rive/clay.riv "$CONTENTS/Resources/Clay/"; fi
# Updates compare this number, so it has to grow with every release.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD 2>/dev/null || echo 1)" "$CONTENTS/Info.plist"

# Sparkle's helpers for sandboxed apps are left out, as Underlay isn't one.
SPARKLE=$CONTENTS/Frameworks/Sparkle.framework
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$SPARKLE"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices" "$SPARKLE/Headers" "$SPARKLE/PrivateHeaders" "$SPARKLE/Modules" \
    "$SPARKLE/Versions/B/Headers" "$SPARKLE/Versions/B/PrivateHeaders" "$SPARKLE/Versions/B/Modules"
# Rive's runtime, which plays Clay's animation.
RIVE=$CONTENTS/Frameworks/RiveRuntime.framework
ditto .build/artifacts/rive-ios/RiveRuntime/RiveRuntime.xcframework/macos-arm64_x86_64/RiveRuntime.framework "$RIVE"
rm -rf "$RIVE/Headers" "$RIVE/Modules" "$RIVE/Versions/A/Headers" "$RIVE/Versions/A/Modules"
# A build for this Mac has nothing in it for the other chip. macOS warns about programs for Intel.
if [ "${1:-}" != "--universal" ]; then
    for part in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
        lipo "$SPARKLE/Versions/B/$part" -thin "$(uname -m)" -output "$SPARKLE/Versions/B/$part"
    done
    lipo "$RIVE/Versions/A/RiveRuntime" -thin "$(uname -m)" -output "$RIVE/Versions/A/RiveRuntime"
fi
install_name_tool -add_rpath @executable_path/../Frameworks "$CONTENTS/MacOS/Underlay" 2>/dev/null
# Swift adds the build Mac's Xcode folder to the places to load libraries from. The finished app needs nothing from there.
otool -l "$CONTENTS/MacOS/Underlay" | awk '/ path \/Applications\// { print $2 }' | sort -u | while read -r place; do
    install_name_tool -delete_rpath "$place" "$CONTENTS/MacOS/Underlay" 2>/dev/null
done

IDENTITY=-
if [ "${1:-}" != "--universal" ] && [ "$APP" = "$MAIN" ]; then
    # By its hash: it isn't a trusted certificate, and its name could be given twice.
    LOCAL=$(security find-identity -p codesigning | awk '/"Underlay Local Signing"/ && !found { print $2; found = 1 }')
    IDENTITY=${LOCAL:--}
fi
# The only libraries from outside macOS that Underlay may load are this exact Sparkle and this exact Rive runtime. Otherwise a
# program that swaps a file inside the app would run as Underlay, with the permissions given to it. Checked by macOS itself; both
# chips have a hash of their own.
ONLY_THESE=$(mktemp)
trap 'rm -f "$ONLY_THESE"' EXIT
only_these() {
    echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>cdhash</key><dict><key>$in</key><array>'
    for framework in "$SPARKLE:Versions/B/Sparkle" "$RIVE:Versions/A/RiveRuntime"; do
        for arch in $(lipo -archs "${framework%%:*}/${framework#*:}"); do
            echo "<data>$(codesign -dvvv -a "$arch" "${framework%%:*}" 2>&1 | awk -F= '/^CDHash=/ { print $2 }' | xxd -r -p | base64)</data>"
        done
    done
    echo '</array></dict></dict></plist>'
}
# From the inside out.
for part in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE" "$RIVE" "$APP"; do
    # With the hardened runtime no other program can load its code into Underlay and use the permissions given to it.
    OPTIONS=(--options runtime)
    # Only the app itself gets the certificate: permissions depend on the app alone, and a key that asks each time asks once.
    SIGNER=-
    if [ "$part" = "$APP" ]; then
        SIGNER=$IDENTITY
        only_these > "$ONLY_THESE"
        OPTIONS+=(--entitlements scripts/Underlay.entitlements --library-constraint "$ONLY_THESE" --enforce-constraint-validity)
    fi
    OUTPUT=$(codesign --force --timestamp=none "${OPTIONS[@]}" --sign "$SIGNER" "$part" 2>&1) || { echo "$OUTPUT" >&2; exit 1; }
done
codesign --verify --deep --strict "$APP"
# Tells macOS about this build at once, with its icon, which Notification Center shows beside Underlay's alerts.
# When the icon itself changes, alerts can keep the one macOS drew before until the Mac restarts: see README, Build and start.
[ "$APP" = "$MAIN" ] && /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
echo "$APP"
