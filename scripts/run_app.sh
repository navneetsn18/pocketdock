#!/usr/bin/env bash
set -euo pipefail

swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/ParcelApp"
APP_DIR="Parcel.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/ParcelApp"
if [ -f ".env" ]; then
    cp ".env" "$APP_DIR/Contents/Resources/.env"
fi

cat > "$APP_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>ParcelApp</string>
    <key>CFBundleIdentifier</key>
    <string>com.parcel.tracker</string>
    <key>CFBundleName</key>
    <string>Parcel</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

echo "Built $APP_DIR — launching..."
open "$APP_DIR"
