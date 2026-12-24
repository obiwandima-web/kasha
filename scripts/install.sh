#!/bin/bash
# Builds Kasha, puts it into Applications and leaves a shortcut on the Desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
if pgrep -x Kasha >/dev/null; then echo "Kasha is open. Finish the recording, quit it and run this again."; exit 1; fi
./scripts/build.sh
DEST=/Applications; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
rm -rf "$DEST/Kasha.app"
ditto build/Kasha.app "$DEST/Kasha.app"
[ -e "$HOME/Desktop/Kasha" ] || [ -L "$HOME/Desktop/Kasha" ] || ln -s "$DEST/Kasha.app" "$HOME/Desktop/Kasha"
echo "Installed to $DEST/Kasha.app"
[ "${1:-}" = --no-open ] || open "$DEST/Kasha.app"
