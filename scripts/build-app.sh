#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="iland"
VERSION="${VERSION:-0.2.0}"
BUILD_NUMBER="${BUILD_NUMBER:-2}"
APP_BUNDLE="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICON_PATH="$ROOT_DIR/Assets/AppIcon.icns"

if [[ ! -f "$ICON_PATH" ]]; then
    echo "Generating AppIcon.icns..."
    swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICON_PATH"
fi

echo "Building release binary..."
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    swift build -c release --arch arm64 --arch x86_64 --package-path "$ROOT_DIR"
    BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path --package-path "$ROOT_DIR")/${APP_NAME}"
else
    swift build -c release --package-path "$ROOT_DIR"
    BIN_PATH="$(swift build -c release --show-bin-path --package-path "$ROOT_DIR")/${APP_NAME}"
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ICON_PATH" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>iland</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.iland.notch</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>iland</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>iland reads upcoming calendar events to display Meeting Glance countdowns and join links.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>iland reads upcoming calendar events to display Meeting Glance countdowns and join links.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>iland controls Apple Music and Spotify playback directly from the notch.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Built $APP_BUNDLE (v${VERSION})"
echo "Run with: open \"$APP_BUNDLE\""
