#!/bin/bash
# Builds build/NiteCap.app for Apple silicon. Needs Xcode or the Command Line Tools.
# VERSION and BUILD come from CI; a local build uses the VERSION file.
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${VERSION:-$(cat VERSION 2>/dev/null || echo 0.0.0)}"
BUILD="${BUILD:-1}"
APP="build/NiteCap.app"

if ! xcrun --find swift >/dev/null 2>&1; then
  echo "Swift not found. Install the Command Line Tools with:  xcode-select --install" >&2; exit 1
fi
echo "→ Compiling…"
swift build -c release --arch arm64 --product NiteCapApp
BIN="$(swift build -c release --arch arm64 --show-bin-path)"

rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/NiteCapApp" "$APP/Contents/MacOS/NiteCap"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"

ICONSET="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier com.au12.nitecap "$APP"
echo "✓ Built $APP ($VERSION)"
