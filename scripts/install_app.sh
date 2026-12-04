#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/PockerApp"
APP_DIR="Pocker.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/PockerApp"

if [ -f ".env" ]; then
    cp ".env" "$APP_DIR/Contents/Resources/.env"
fi
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

VERSION="$(git describe --tags --abbrev=0 2>/dev/null || echo "2.0.0")"
VERSION="${VERSION#v}"

cat > "$APP_DIR/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PockerApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.pocker.app</string>
    <key>CFBundleName</key>
    <string>Pocker</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Pocker reads your Calendar to show upcoming meetings and send 5-minute alerts.</string>
    <key>NSRemindersFullAccessUsageDescription</key>
    <string>Pocker syncs with Apple Reminders so you can view and complete tasks from the menu bar.</string>
    <key>NSContactsUsageDescription</key>
    <string>Pocker reads contact birthdays to remind you of upcoming celebrations.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Pocker can send quick notes directly to Apple Notes.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR" || true

rm -rf /Applications/Pocker.app /Applications/Parcel.app
cp -R "$APP_DIR" /Applications/Pocker.app

echo "Installed /Applications/Pocker.app — launching..."
open /Applications/Pocker.app
