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
  <key>NSBluetoothAlwaysUsageDescription</key><string>Old Hand shows the battery level of your AirPods and other Bluetooth devices, if your board asks for it.</string>
  <key>NSMicrophoneUsageDescription</key><string>Old Hand shows how loud your microphone is while a tablet has the meter on screen. Nothing is recorded.</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Old Hand shows your next meetings on your board and joins them for you. It never changes your calendar.</string>
  <key>NSCalendarsUsageDescription</key><string>Old Hand shows your next meetings on your board and joins them for you. It never changes your calendar.</string>
  <key>NSAppleEventsUsageDescription</key><string>Old Hand controls Spotify and shows what it is playing, and switches dark mode, when your board asks for it.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Old Hand serves your board to the tablets you pair on this network.</string>
</dict></plist>
PLIST
# A steady identity keeps macOS permissions across rebuilds. SIGN_ID wins, then the one from make-signing-cert.sh.
if [ -z "${SIGN_ID:-}" ]; then
  SIGN_ID="$(security find-identity -p codesigning 2>/dev/null | awk '/"Old Hand Local Signing"/{print $2; exit}')" || true
fi
codesign --force --options runtime --entitlements scripts/entitlements.plist --sign "${SIGN_ID:--}" "$APP"
echo "Built $APP"
