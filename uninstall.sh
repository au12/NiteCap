#!/bin/bash
# Removes NiteCap and everything it saved (asks for your password).
set -uo pipefail
# Quitting puts F5 and F6 back and hands the backlight to macOS.
osascript -e 'tell application "NiteCap" to quit' >/dev/null 2>&1 || true
sleep 2
pkill -x NiteCap 2>/dev/null || true
sudo rm -rf /Applications/NiteCap.app
sudo pkgutil --forget com.au12.nitecap.app >/dev/null 2>&1 || true
sudo pkgutil --forget com.au12.nitecap.launch >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Application Support/NiteCap" "$HOME/Library/Logs/NiteCap"
defaults delete com.au12.nitecap >/dev/null 2>&1 || true
echo "✓ NiteCap removed"
