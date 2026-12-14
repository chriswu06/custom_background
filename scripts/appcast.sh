#!/bin/bash
# Prints the signed appcast for one zipped app: appcast.sh ZIP DOWNLOAD_URL NOTES_URL [PRIVATE_KEY_FILE]
# Without a key file, the key comes from the Keychain, where Sparkle's generate_keys put it.
set -euo pipefail
ZIP=$1 URL=$2 NOTES=$3 KEY=${4:-}
TOOLS="$(dirname "$0")/../.build/artifacts/sparkle/Sparkle/bin"
INFO=$(mktemp) FEED=$(mktemp).xml
trap 'rm -f "$INFO" "$FEED" "${FEED%.xml}"' EXIT
unzip -p "$ZIP" '*.app/Contents/Info.plist' -x '*/Frameworks/*' > "$INFO"
get() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO"; }
sign() { if [ -n "$KEY" ]; then "$TOOLS/sign_update" --ed-key-file "$KEY" "$1"; else "$TOOLS/sign_update" "$1"; fi; }
SIGNED=$(sign "$ZIP")
cat > "$FEED" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>$(get CFBundleName)</title>
    <item>
      <title>$(get CFBundleShortVersionString)</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:bundleIdentifier>$(get CFBundleIdentifier)</sparkle:bundleIdentifier>
      <sparkle:version>$(get CFBundleVersion)</sparkle:version>
      <sparkle:shortVersionString>$(get CFBundleShortVersionString)</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(get LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$NOTES</sparkle:fullReleaseNotesLink>
      <enclosure url="$URL" type="application/octet-stream" $SIGNED/>
    </item>
  </channel>
</rss>
XML
# Underlay refuses a list that isn't signed, so nobody can offer it an older version or other links.
sign "$FEED" >&2
cat "$FEED"
