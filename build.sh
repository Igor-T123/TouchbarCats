#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=0
case "${1:-}" in
    "") ;;
    --install) INSTALL=1 ;;
    *) echo "Użycie: ./build.sh [--install]" >&2; exit 2 ;;
esac
if [[ $# -gt 1 ]]; then echo "Użycie: ./build.sh [--install]" >&2; exit 2; fi

python3 -I tools/validate_sprites.py Sprites/cats.json
swift run CatsCoreChecks
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
APP=build/TouchbarCats.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/TouchbarCats" "$APP/Contents/MacOS/TouchbarCats"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Sprites/cats.json "$APP/Contents/Resources/cats.json"
codesign --force -s - "$APP"
codesign -v "$APP"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

if [[ $INSTALL == 1 ]]; then
    pkill -x TouchbarCats || true
    # Wait for graceful SIGTERM cleanup so the old instance removes its Control Strip item.
    for _ in $(seq 1 20); do
        pgrep -x TouchbarCats >/dev/null || break
        sleep 0.1
    done
    rm -rf /Applications/TouchbarCats.app
    ditto "$APP" /Applications/TouchbarCats.app
    echo "/Applications/TouchbarCats.app"
else
    echo "$APP"
fi
