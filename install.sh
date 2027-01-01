#!/bin/bash
# From a source checkout: builds NiteCap, packs dist/NiteCap.pkg and opens the installer.
# (For a finished build, download the .pkg from GitHub Releases instead.)
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
scripts/make_pkg.sh
open dist/NiteCap.pkg
