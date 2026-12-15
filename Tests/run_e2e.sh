#!/bin/bash
# End-to-end check against the running "Mission Control Extras".
# It opens and closes Mission Control and moves the pointer for about a minute: don't touch the
# mouse or keyboard meanwhile. Only windows of its own test app are closed, hidden or quit.
# The terminal (or app) running this needs Accessibility access.
#   Tests/run_e2e.sh                 all rounds
#   Tests/run_e2e.sh round1 round3   selected rounds
set -euo pipefail
cd "$(dirname "$0")"
OUT="../build/tests"
mkdir -p "$OUT/TestWin.app/Contents/MacOS"

xcrun swiftc -O -o "$OUT/TestWin.app/Contents/MacOS/testwin" TestWin.swift
cat > "$OUT/TestWin.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.MissionControlExtras.TestWin</string>
<key>CFBundleExecutable</key><string>testwin</string>
<key>CFBundleName</key><string>TestWin</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$OUT/TestWin.app" >/dev/null 2>&1 || true
xcrun swiftc -O -o "$OUT/e2e" E2E.swift

"$OUT/e2e" "$@"
