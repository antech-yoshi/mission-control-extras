#!/bin/bash
# Builds "Mission Control Extras.app" into ./build.
#   ./build.sh            build only
#   ./build.sh install    build, then replace /Applications/Mission Control Extras.app and launch it
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Mission Control Extras"
EXECUTABLE="MissionControlExtras"
BUNDLE_ID="local.MissionControlExtras"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
MIN_MACOS="14.0"

if [ ! -f Resources/AppIcon.icns ]; then
  echo "==> Drawing app icon"
  swift Tools/make_icon.swift Resources
fi

echo "==> Compiling"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD_DIR/obj"
for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target "$ARCH-apple-macos$MIN_MACOS" \
    -module-name "$EXECUTABLE" \
    -o "$BUILD_DIR/obj/$EXECUTABLE-$ARCH" Sources/*.swift \
    -framework Cocoa -framework ApplicationServices -framework ServiceManagement
done
lipo -create -output "$APP/Contents/MacOS/$EXECUTABLE" "$BUILD_DIR/obj/$EXECUTABLE-arm64" "$BUILD_DIR/obj/$EXECUTABLE-x86_64"

echo "==> Assembling bundle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/en.lproj Resources/ja.lproj "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# A stable signing identity keeps the Accessibility permission valid across rebuilds.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
echo "==> Signing with: $([ "$IDENTITY" = "-" ] && echo "ad-hoc" || echo "$IDENTITY" | sed -E 's/\(.*\)//')"
codesign --force --timestamp=none --identifier "$BUNDLE_ID" --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "==> Built $APP"

if [ "${1:-}" = "install" ]; then
  DEST="/Applications/$APP_NAME.app"
  echo "==> Installing to $DEST"
  pkill -x "$EXECUTABLE" 2>/dev/null || true
  sleep 0.5
  rm -rf "$DEST"
  ditto "$APP" "$DEST"
  open "$DEST"
  echo "==> Launched $DEST"
fi
