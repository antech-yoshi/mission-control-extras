#!/bin/bash
# Builds "Mission Control Extras.app" into ./build.
#   ./build.sh            build only
#   ./build.sh install    build, then replace /Applications/Mission Control Extras.app and launch it
# The build number (CFBundleVersion) is the date of the current commit (UTC, e.g. 20261214.063012), and the
# GitHub repository the app checks for updates comes from the origin URL (scripts/app-version.sh).
# scripts/release.sh builds and publishes a GitHub Release, which the app finds and installs itself.
set -euo pipefail
cd "$(dirname "$0")"
source scripts/app-version.sh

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
    -o "$BUILD_DIR/obj/$EXECUTABLE-$ARCH" Sources/*.swift Sources/AppCommon/*.swift \
    -framework Cocoa -framework ApplicationServices -framework ServiceManagement
done
lipo -create -output "$APP/Contents/MacOS/$EXECUTABLE" "$BUILD_DIR/obj/$EXECUTABLE-arm64" "$BUILD_DIR/obj/$EXECUTABLE-x86_64"

echo "==> Assembling bundle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
app_stamp_info "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/en.lproj Resources/ja.lproj "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# A stable signing identity keeps the Accessibility permission valid across rebuilds, and lets the app
# update itself: it only installs a new version signed by the same certificate.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
IDENTITY="${IDENTITY:--}"
echo "==> Signing with: $([ "$IDENTITY" = "-" ] && echo "ad-hoc" || echo "$IDENTITY" | sed -E 's/\(.*\)//')"
codesign --force --timestamp=none --identifier "$BUNDLE_ID" --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
[ "$IDENTITY" = "-" ] && echo "    (ad-hoc signed: this build cannot update itself from GitHub Releases)"
echo "==> Built $APP (build $APP_BUILD${APP_COMMIT:+, commit $APP_COMMIT})"
[ -n "$APP_REPOSITORY" ] || echo "    (origin is not a GitHub repository: this build does not check for updates)"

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
