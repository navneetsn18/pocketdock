#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

if [ -d "/Applications/Xcode.app" ] && [ -d "PocketDock.xcodeproj" ]; then
    echo "Building PocketDock.app and PocketDockWidgets.appex with Xcode..."
    DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
        -project PocketDock.xcodeproj \
        -scheme PocketDock \
        -configuration Release \
        -allowProvisioningUpdates \
        -derivedDataPath /tmp/PocketDockDerivedData \
        build
    APP_DIR="PocketDock.app"
    rm -rf "$APP_DIR"
    cp -R "/tmp/PocketDockDerivedData/Build/Products/Release/PocketDock.app" "$APP_DIR"
    pluginkit -r "/tmp/PocketDockDerivedData/Build/Products/Release/PocketDock.app/Contents/PlugIns/PocketDockWidgets.appex" >/dev/null 2>&1 || true
    rm -rf "/tmp/PocketDockDerivedData/Build/Products/Release/PocketDock.app" "/tmp/PocketDockDerivedData/Build/Products/Release/PocketDockWidgets.appex"
else
    swift build -c release
    BIN_DIR="$(swift build -c release --show-bin-path)"
    BIN_PATH="$BIN_DIR/PocketDockApp"
    WIDGET_BIN_PATH="$BIN_DIR/PocketDockWidgets"
    APP_DIR="PocketDock.app"

    rm -rf "$APP_DIR"
    mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/PlugIns/PocketDockWidgets.appex/Contents/MacOS"
    cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/PocketDockApp"
    cp "$WIDGET_BIN_PATH" "$APP_DIR/Contents/PlugIns/PocketDockWidgets.appex/Contents/MacOS/PocketDockWidgets"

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
    <string>PocketDockApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.pocketdock.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PocketDock</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>PocketDock reads your Calendar to show upcoming meetings and send 5-minute alerts.</string>
    <key>NSRemindersFullAccessUsageDescription</key>
    <string>PocketDock syncs with Apple Reminders so you can view and complete tasks from the menu bar.</string>
    <key>NSContactsUsageDescription</key>
    <string>PocketDock reads contact birthdays to remind you of upcoming celebrations.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>PocketDock can send quick notes directly to Apple Notes.</string>
</dict>
</plist>
EOF

    cat > "$APP_DIR/Contents/PlugIns/PocketDockWidgets.appex/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>PocketDock Widgets</string>
    <key>CFBundleExecutable</key>
    <string>PocketDockWidgets</string>
    <key>CFBundleIdentifier</key>
    <string>com.pocketdock.app.widgets</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PocketDockWidgets</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
EOF

    SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
    if [ -z "$SIGN_IDENTITY" ]; then
        SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1 || true)"
    fi
    if [ -z "$SIGN_IDENTITY" ] && security find-identity -v -p codesigning 2>/dev/null | grep -q '"PocketDock Signing"'; then
        SIGN_IDENTITY="PocketDock Signing"
    fi
    if [ -n "$SIGN_IDENTITY" ]; then
        echo "Signing $APP_DIR with '$SIGN_IDENTITY'..."
        codesign --force --sign "$SIGN_IDENTITY" --entitlements Resources/PocketDockWidgets.entitlements "$APP_DIR/Contents/PlugIns/PocketDockWidgets.appex"
        codesign --force --sign "$SIGN_IDENTITY" --entitlements Resources/PocketDock.entitlements "$APP_DIR"
    else
        echo "Warning: 'PocketDock Signing' identity not found; falling back to ad-hoc signing (-)."
        codesign --force --sign - --entitlements Resources/PocketDockWidgets.entitlements "$APP_DIR/Contents/PlugIns/PocketDockWidgets.appex" || true
        codesign --force --sign - --entitlements Resources/PocketDock.entitlements "$APP_DIR" || true
    fi
fi

pkill -x PocketDockApp || true
pkill -x PocketDock || true
rm -rf /Applications/PocketDock.app /Applications/Pocker.app /Applications/Parcel.app
cp -R "$APP_DIR" /Applications/PocketDock.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/PocketDock.app >/dev/null 2>&1 || true
pluginkit -e use -i com.pocketdock.app.widgets >/dev/null 2>&1 || true
killall chronod NotificationCenter >/dev/null 2>&1 || true

echo "Installed /Applications/PocketDock.app — launching..."
open /Applications/PocketDock.app
