#!/bin/bash
# Builds dist/Old Hand.app from source. Needs only the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${VERSION:-0.1.0}"
swift build -c release --product OldHand
BIN="$(swift build -c release --show-bin-path)"
APP="dist/Old Hand.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/OldHand" "$APP/Contents/MacOS/OldHand"
cp -R Sources/OldHandCore/Web "$APP/Contents/Resources/Web"
cp LICENSE "$APP/Contents/Resources/LICENSE"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.chriswdixon.oldhand</string>
  <key>CFBundleName</key><string>Old Hand</string>
  <key>CFBundleExecutable</key><string>OldHand</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Old Hand reads and moves through the current track in Music or Spotify, and switches dark mode, when your board asks for it.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Old Hand serves your board to the tablets you pair on this network.</string>
</dict></plist>
PLIST
# Set SIGN_ID to a signing identity to keep macOS permissions across rebuilds.
codesign --force --options runtime --entitlements scripts/entitlements.plist --sign "${SIGN_ID:--}" "$APP"
echo "Built $APP"
