#!/bin/bash
# CI: a whole update on a real Mac. Puts an older, signed NiteCap in Applications, offers it the build in dist/
# through a local file, and checks it ends up running the new one. Then offers a fake, which must be refused.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=/Applications/NiteCap.app
LOG="$HOME/Library/Logs/NiteCap/trace.log"
WORK="$(mktemp -d)"
ZIP="$PWD/dist/NiteCap-$VERSION-mac.zip"
version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist"; }
fail() { echo "::error::$1"; tail -15 "$LOG" || true; cat "$HOME/Library/Logs/NiteCap/update.log" || true; exit 1; }
offer() { # version, zip
  printf '{"tag_name":"v%s","assets":[{"name":"NiteCap-%s-mac.zip","browser_download_url":"file://%s"}]}' "$1" "$1" "$2" > "$WORK/latest.json"
}
quit() { pkill -x NiteCap || true; sleep 3; }
quit

[ -w "$APP" ] || fail "The installer left the app owned by somebody else, so an update would need a password"
ditto build/NiteCap.app "$WORK/NiteCap.app"
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 0.0.1' "$WORK/NiteCap.app/Contents/Info.plist"
scripts/apple-sign.sh app "$WORK/NiteCap.app"
rm -rf "$APP"; ditto "$WORK/NiteCap.app" "$APP"
[ "$(version)" = 0.0.1 ] || fail "The old version isn't in place"

echo "== a fake, signed by nobody"
ditto build/NiteCap.app "$WORK/fake/NiteCap.app"
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 9.9.9' "$WORK/fake/NiteCap.app/Contents/Info.plist"
codesign --force --sign - --identifier com.au12.nitecap "$WORK/fake/NiteCap.app"
ditto -c -k --keepParent "$WORK/fake/NiteCap.app" "$WORK/fake.zip"
offer 9.9.9 "$WORK/fake.zip"
NITECAP_UPDATE_API="file://$WORK/latest.json" "$APP/Contents/MacOS/NiteCap" --update & sleep 12
[ "$(version)" = 0.0.1 ] || fail "It installed a fake"
grep -q "isn't signed by NiteCap's developer" "$LOG" || fail "It didn't say why it refused the fake"
quit

echo "== the real one"
offer "$VERSION" "$ZIP"
NITECAP_UPDATE_API="file://$WORK/latest.json" "$APP/Contents/MacOS/NiteCap" --update &
for _ in $(seq 1 60); do [ "$(version 2>/dev/null)" = "$VERSION" ] && pgrep -x NiteCap >/dev/null && break; sleep 1; done
sleep 4
[ "$(version)" = "$VERSION" ] || fail "It's still $(version)"
pgrep -x NiteCap >/dev/null || fail "The new version didn't open"
codesign --verify --deep --strict "$APP" || fail "The new version is damaged"
grep -q "Updated to version $VERSION" "$LOG" || fail "The new version doesn't know it was an update"
cat "$HOME/Library/Logs/NiteCap/update.log"
quit
echo "✓ 0.0.1 updated itself to $VERSION, and the fake was refused"
