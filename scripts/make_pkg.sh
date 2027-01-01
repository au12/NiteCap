#!/bin/bash
# Packs build/NiteCap.app into dist/NiteCap.pkg. SIGN_IDENTITY="Developer ID Installer: …" signs it.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/NiteCap.app"
[ -d "$APP" ] || { echo "Run ./build.sh first" >&2; exit 1; }
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")}"
WORK="build/pkg"
rm -rf "$WORK"; mkdir -p "$WORK/root/Applications" "$WORK/packages" dist
ditto "$APP" "$WORK/root/Applications/NiteCap.app"
chmod 755 pkg/scripts/*/*
# Never let Installer put the app over another copy with the same ID somewhere else.
pkgbuild --analyze --root "$WORK/root" "$WORK/app.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Set :0:BundleIsRelocatable false" "$WORK/app.plist"
pkgbuild --quiet --root "$WORK/root" --component-plist "$WORK/app.plist" --identifier com.au12.nitecap.app \
  --version "$VERSION" --install-location / --ownership recommended --scripts pkg/scripts/app "$WORK/packages/NiteCapApp.pkg"
pkgbuild --quiet --nopayload --identifier com.au12.nitecap.launch --version "$VERSION" --scripts pkg/scripts/launch "$WORK/packages/NiteCapLaunch.pkg"
sed "s/__VERSION__/$VERSION/g" pkg/Distribution.xml > "$WORK/Distribution.xml"
SIGN=()
if [ -n "${SIGN_IDENTITY:-}" ]; then
  SIGN=(--sign "$SIGN_IDENTITY")
  if [ -n "${APPLE_SIGN_KEYCHAIN:-}" ]; then SIGN+=(--keychain "$APPLE_SIGN_KEYCHAIN"); fi
fi
productbuild --quiet --distribution "$WORK/Distribution.xml" --resources pkg/resources \
  --package-path "$WORK/packages" --version "$VERSION" "${SIGN[@]+"${SIGN[@]}"}" dist/NiteCap.pkg
echo "✓ dist/NiteCap.pkg ($VERSION)"
