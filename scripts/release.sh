#!/bin/bash
# Prepares the files of a release in build/release: the zipped app and the appcast that tells Underlay about it.
# It publishes nothing; it prints the command for that. See docs/releasing.md.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO=https://github.com/chriswu06/custom_background
PLIST=Sources/Underlay/Support/Info.plist
TOOLS=.build/artifacts/sparkle/Sparkle/bin
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $PLIST)
TAG=v$VERSION

fail() { echo "$1" >&2; exit 1; }
/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" $PLIST >/dev/null 2>&1 || fail "There is no update key yet. See docs/releasing.md."
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "Commit your changes first, so that the release matches the code."
git ls-remote --exit-code --tags origin "$TAG" >/dev/null 2>&1 && fail "$TAG exists already. Raise CFBundleShortVersionString in $PLIST."
NOTES=docs/releases/$VERSION.md
[ -s "$NOTES" ] || fail "Write what is new in $NOTES first."

swift test --disable-keychain
scripts/build-app.sh --universal
scripts/security-check.sh
OUT=build/release
rm -rf $OUT && mkdir -p $OUT
ZIP=$OUT/Underlay-$VERSION.zip
ditto -c -k --sequesterRsrc --keepParent build/Underlay.app "$ZIP"
scripts/appcast.sh "$ZIP" "$REPO/releases/download/$TAG/$(basename "$ZIP")" "$REPO/releases/tag/$TAG" > $OUT/appcast.xml

echo
echo "Ready in $OUT. To publish, after trying build/Underlay.app:"
echo "gh release create $TAG $ZIP $OUT/appcast.xml --target $(git rev-parse HEAD) --title \"Underlay $VERSION\" --notes-file $NOTES"
