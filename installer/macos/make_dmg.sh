#!/usr/bin/env bash
# Builds a styled drag-to-Applications DMG for Hopper.
# Needs: a release build (flutter build macos) and `brew install create-dmg`.
# Usage: bash installer/macos/make_dmg.sh 1.0.0
set -euo pipefail
cd "$(dirname "$0")/../.."

VERSION="${1:-1.0.0}"
APP="build/macos/Build/Products/Release/Hopper.app"
ART="assets/branding"
WORK="build/dmg"
OUT="dist/Hopper-${VERSION}.dmg"

[ -d "$APP" ] || { echo "Build the app first: flutter build macos --release"; exit 1; }
rm -rf "$WORK" && mkdir -p "$WORK/src" dist
cp -R "$APP" "$WORK/src/"

# Retina background (1x + 2x in one TIFF)
tiffutil -cathidpicheck "$ART/dmg_background.png" "$ART/dmg_background@2x.png" -out "$WORK/background.tiff"

# Volume icon
ICONSET="$WORK/Hopper.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  cp "$ART/macos/app_icon_${s}.png" "$ICONSET/icon_${s}x${s}.png"
  cp "$ART/macos/app_icon_$((s * 2)).png" "$ICONSET/icon_${s}x${s}@2x.png"
done
iconutil -c icns "$ICONSET" -o "$WORK/Hopper.icns"

rm -f "$OUT"
# Finder scripting is sometimes slow on CI machines, so try a few times.
for attempt in 1 2 3; do
  if create-dmg \
      --volname "Hopper" \
      --volicon "$WORK/Hopper.icns" \
      --background "$WORK/background.tiff" \
      --window-pos 200 120 \
      --window-size 660 448 \
      --icon-size 128 \
      --text-size 13 \
      --icon "Hopper.app" 165 200 \
      --hide-extension "Hopper.app" \
      --app-drop-link 495 200 \
      --hdiutil-quiet \
      "$OUT" "$WORK/src/"; then
    echo "Made $OUT"
    exit 0
  fi
  echo "create-dmg failed (attempt $attempt), retrying…"
  rm -f "$OUT" dist/rw.*.dmg
  sleep 5
done
exit 1
