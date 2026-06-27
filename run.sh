#!/usr/bin/env bash
# Build, install to a STABLE location (~/Applications/Mural.app so the login item
# path never goes stale), then relaunch.
set -euo pipefail
cd "$(dirname "$0")"

./build.sh "${1:-Release}"

DEST="$HOME/Applications/Mural.app"
echo "==> installing to $DEST"
pkill -x Mural 2>/dev/null || true
sleep 0.4
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "build/Mural.app" "$DEST"

echo "==> launching"
open "$DEST"
echo "==> Mural is running (look for the menu-bar icon)"
