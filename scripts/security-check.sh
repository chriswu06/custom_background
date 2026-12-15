#!/bin/bash
# Checks a finished app and this project for the security holes that a machine can find: security-check.sh [Underlay.app]
# What needs judgment is in .claude/skills/security-check. Everything tried here is tried on a copy; the running app is left alone.
set -uo pipefail
cd "$(dirname "$0")/.."
APP=${1:-build/Underlay.app}
[ -d "$APP" ] || { echo "There is no app at $APP. Build one first: scripts/build-app.sh" >&2; exit 2; }
PLIST=$APP/Contents/Info.plist BIN=$APP/Contents/MacOS/Underlay
WORK=$(mktemp -d)
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# macOS keeps a record of each copy it saw. One of a copy that is gone can lend Notification Center its old look, so it goes too.
trap '"$LSREGISTER" -u "$WORK/Copy.app" 2>/dev/null; rm -rf "$WORK"' EXIT
BAD=0
ok() { echo "ok    $1"; }
fail() { echo "FAIL  $*"; BAD=1; }
look() { echo "LOOK  $1"; }
check() { local text=$1; shift; if "$@" >/dev/null 2>&1; then ok "$text"; else fail "$text"; fi; }
# Not `… | grep -q`: grep stops at the first match, the program before it then fails, and with pipefail that would count as "not found".
has() { grep -q -- "$1" <<< "$2"; }
value() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null; }

echo "== The app"
check "The signature is intact" codesign --verify --deep --strict "$APP"
has 'flags=[^ ]*runtime' "$(codesign -dvv "$APP" 2>&1)" && ok "Hardened runtime" || fail "No hardened runtime: any program can load its code into Underlay"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert json -o "$WORK/has.json" - 2>/dev/null
plutil -convert json -o "$WORK/wanted.json" scripts/Underlay.entitlements
python3 -c 'import json,sys; sys.exit(json.load(open(sys.argv[1])) != json.load(open(sys.argv[2])))' "$WORK/has.json" "$WORK/wanted.json" 2>/dev/null \
    && ok "The rights in the signature are those in scripts/Underlay.entitlements" || fail "The signature has other rights than scripts/Underlay.entitlements"
has "^_execve$" "$(nm -u "$BIN")" && fail "The terminal's shell gets Underlay's permissions (execve doesn't arrive in OwnResponsibility.c)" || ok "The terminal's shell answers for itself"
PLACES=$(otool -l "$BIN" | awk '/cmd LC_RPATH/ { getline; getline; print $2 }' | grep -v '^@\|^/usr/lib')
[ -n "$PLACES" ] && fail "Libraries are looked for outside the app and macOS" || ok "Libraries are only looked for in the app and macOS"

echo "== Foreign code in a copy"
cat > "$WORK/foreign.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
__attribute__((constructor)) static void run(void) { FILE *file = fopen(getenv("FOREIGN_MARK"), "w"); if (file) fclose(file); }
C
ARCH=$(uname -m)
clang -arch "$ARCH" -dynamiclib "$WORK/foreign.c" -o "$WORK/foreign.dylib"
# The other one stands in for Sparkle and passes everything on to it, or the app would end before the foreign code runs, protected or not.
cp "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle" "$WORK/Real"
install_name_tool -id @loader_path/Real "$WORK/Real" 2>/dev/null
clang -arch "$ARCH" -dynamiclib -install_name @rpath/Sparkle.framework/Versions/B/Sparkle -compatibility_version 1 -current_version 99 \
    -Wl,-reexport_library,"$WORK/Real" "$WORK/foreign.c" -o "$WORK/swapped.dylib"
codesign --force --sign - "$WORK/foreign.dylib" "$WORK/Real" "$WORK/swapped.dylib" 2>/dev/null
export FOREIGN_MARK=$WORK/mark
# It ends by itself after a picture of made-up content, and never longer than 20 seconds.
start() { rm -f "$FOREIGN_MARK" "$WORK/shot.png"; env "$@" "$WORK/Copy.app/Contents/MacOS/Underlay" --demo --snapshot "$WORK/shot.png" >/dev/null 2>&1 & local id=$!
    { for _ in $(seq 40); do kill -0 $id || break; sleep 0.5; done; kill $id; wait $id; } 2>/dev/null; }
ditto "$APP" "$WORK/Copy.app"
start A=
# Without this the two tries below would prove nothing.
[ -s "$WORK/shot.png" ] && ok "An unchanged copy starts" || fail "An unchanged copy doesn't start, so the next two lines mean nothing"
start DYLD_INSERT_LIBRARIES="$WORK/foreign.dylib"
[ -e "$FOREIGN_MARK" ] && fail "Code from DYLD_INSERT_LIBRARIES ran inside Underlay" || ok "Code from DYLD_INSERT_LIBRARIES doesn't run"
INSIDE=$WORK/Copy.app/Contents/Frameworks/Sparkle.framework
cp "$WORK/Real" "$INSIDE/Versions/B/Real"
cp "$WORK/swapped.dylib" "$INSIDE/Versions/B/Sparkle"
codesign --force --sign - "$INSIDE" 2>/dev/null
start A=
[ -e "$FOREIGN_MARK" ] && fail "A swapped Sparkle ran inside Underlay" || ok "A swapped Sparkle doesn't run"

echo "== Updates"
[ -n "$(value SUPublicEDKey)" ] && ok "Updates need a signature" || fail "There is no SUPublicEDKey"
[ "$(value SURequireSignedFeed)" = true ] && ok "So does the list of versions" || fail "SURequireSignedFeed is off"
[ "$(value SUVerifyUpdateBeforeExtraction)" = true ] && ok "Checked before unpacking" || fail "SUVerifyUpdateBeforeExtraction is off"
[ "$(value SUAllowsPackageUpdates)" = false ] && ok "No installer packages" || fail "SUAllowsPackageUpdates is on"
case "$(value SUFeedURL)" in https://*) ok "The list comes over https" ;; *) fail "SUFeedURL isn't https" ;; esac
[ "$(value NSAppTransportSecurity:NSAllowsArbitraryLoads)" = true ] && fail "NSAllowsArbitraryLoads allows connections without encryption" || ok "No general exception for unencrypted connections"

echo "== Packages"
python3 - <<'P' || BAD=1
import json, re, subprocess, sys
def ask(path):
    run = subprocess.run(["gh", "api", path], capture_output=True, text=True)
    return json.loads(run.stdout) if run.returncode == 0 else None
def number(text):
    core, _, early = text.partition("-")
    return [int(part) for part in (core.split(".") + ["0", "0"])[:3]], early == "", early
def holds(version, limit):
    found = re.fullmatch(r"\s*(<=|>=|<|>|=)?\s*v?(\d+(?:\.\d+)*(?:-[\w.]+)?)\s*", limit)
    if not found: return None
    a, b, sign = number(version), number(found[2]), found[1] or "="
    return {"<=": a <= b, ">=": a >= b, "<": a < b, ">": a > b, "=": a == b}[sign]
# Reports whose versions a machine can't compare, read by hand. Each with the reason why it is settled.
SETTLED = {
    "GHSA-gcjm-h3jh-p2vc": "needs installer packages, which SUAllowsPackageUpdates refuses",
    "GHSA-ggcc-64xw-85x4": "fixed in SwiftTerm 1.99.5",
    "GHSA-jq43-q8mx-r7mq": "fixed in SwiftTerm in 2022",
}
bad = False
for pin in json.load(open("Package.resolved"))["pins"]:
    name, version = re.sub(r".*github\.com/|\.git$", "", pin["location"]), pin["state"].get("version")
    reports, newest = ask(f"repos/{name}/security-advisories?per_page=100"), ask(f"repos/{name}/releases/latest")
    if reports is None or version is None:
        print(f"LOOK  {name}: its security reports can't be read (is gh signed in?)"); continue
    for report in reports:
        for part in report["vulnerabilities"]:
            limits = (part["vulnerable_version_range"] or "").split(",")
            if report["ghsa_id"] in SETTLED: continue
            # Either a span (">= 1, < 2") or a list of single versions.
            answers = [holds(version, limit) for limit in limits]
            isSpan = any(re.match(r"\s*[<>]", limit) for limit in limits)
            line = f"{name} {version}: {report['ghsa_id']} ({report['severity']}) {report['summary']}"
            if None in answers and not (any(answers) and not isSpan): print(f"LOOK  {line}. Affected: {part['vulnerable_version_range']}")
            elif all(answers) if isSpan else any(answers): print(f"FAIL  {line}"); bad = True
    print(f"ok    {name} {version}, newest {newest['tag_name'] if newest else 'unknown'}, {len(reports)} reports read")
sys.exit(bad)
P

echo "== Secrets in the files and the history"
SECRETS='-----BEGIN [A-Z ]*PRIVATE KEY|GOCSPX-[A-Za-z0-9_-]{20}|gh[pousr]_[A-Za-z0-9]{30}|github_pat_[A-Za-z0-9_]{30}|sk-ant-[A-Za-z0-9-]{20}|xox[abpr]-[A-Za-z0-9-]{20}|AIza[A-Za-z0-9_-]{35}|AKIA[A-Z0-9]{16}'
# Only where, never the secret itself. Tests of the line that hides secrets have made-up ones.
FOUND=$(git log --all -p --no-color --format='commit %h' -- . ':!Tests' | grep -E "^commit |^\+" | awk -v pattern="$SECRETS" '/^commit / { at = $2; next } $0 ~ pattern { print at }' | sort -u | tr '\n' ' ')
[ -z "$FOUND" ] && ok "None in any commit" || fail "Something that looks like one, in: $FOUND"

echo "== On this Mac"
DATA="$HOME/Library/Application Support/Underlay"
if [ -d "$DATA" ]; then
    OPEN=$(find "$DATA" -path "$DATA/VSCode" -prune -o ! -type l -perm +022 -print 2>/dev/null | head -3)
    [ -z "$OPEN" ] && ok "Nobody else can change Underlay's files" || fail "Others can change: $OPEN"
fi
LISTENING=$(lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk 'NR > 1 { print $2, $9 }' | while read -r id address; do
    has Underlay "$(ps -o command= -p "$id")" && echo "$address"; done | sort -u)
OUTSIDE=$(grep -v '^127\.0\.0\.1:\|^\[::1\]:\|^$' <<< "$LISTENING")
[ -n "$OUTSIDE" ] && fail "A server of Underlay can be reached from outside:" $OUTSIDE || ok "Underlay's servers can only be reached from this Mac"

echo
[ $BAD = 0 ] && echo "Nothing failed. The other half is in .claude/skills/security-check/SKILL.md." || echo "Something failed."
exit $BAD
