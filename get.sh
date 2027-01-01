#!/bin/bash
# Downloads the newest NiteCap installer and opens it.
#   curl -fsSL https://raw.githubusercontent.com/au12/NiteCap/main/get.sh | bash
set -euo pipefail
if [ "$(uname -m)" != arm64 ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" != 1 ]; then
  echo "NiteCap needs an Apple silicon MacBook." >&2; exit 1
fi
DEST="$HOME/Downloads/NiteCap.pkg"
echo "→ Downloading NiteCap to Downloads…"
curl -fsSL -o "$DEST" "https://github.com/au12/NiteCap/releases/latest/download/NiteCap.pkg"
echo "→ Opening the installer"
open "$DEST"
