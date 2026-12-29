#!/bin/bash
# Builds PrayerBar.app, puts it in Applications (replacing an older one) and opens it.
set -e
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple's developer tools are missing. Run: xcode-select --install"
  exit 1
fi
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 13 ]; then
  echo "PrayerBar needs macOS 13 or newer. This Mac has $(sw_vers -productVersion)."
  exit 1
fi
APP="PrayerBar.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>PrayerBar</string>
  <key>CFBundleExecutable</key><string>PrayerBar</string>
  <key>CFBundleIdentifier</key><string>local.prayerbar.app</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.5</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
P
echo "Building..."
xcrun swiftc -parse-as-library -swift-version 5 -O -target "$(uname -m)-apple-macos13.0" PrayerBar.swift -o "$APP/Contents/MacOS/PrayerBar"
codesign --force --sign - "$APP"
pkill -x PrayerBar || true
sleep 1
rm -rf "/Applications/PrayerBar.app"
ditto "$APP" "/Applications/PrayerBar.app"
rm -rf "$APP"
echo "Done. Look for the next prayer at the top right of your screen."
open "/Applications/PrayerBar.app"
