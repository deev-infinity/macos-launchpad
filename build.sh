#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Launchpad"
BUNDLE_DIR="$PROJECT_DIR/build/${APP_NAME}.app"
ICONSET_DIR="$PROJECT_DIR/build/AppIcon.iconset"
ICNS_PATH="$PROJECT_DIR/build/AppIcon.icns"

echo "1. Building native Apple Silicon (arm64) release binary..."
cd "$PROJECT_DIR"
arch -arm64 swift build -c release

BIN_PATH="$(arch -arm64 swift build -c release --show-bin-path)/${APP_NAME}"
if [ ! -f "$BIN_PATH" ]; then
    echo "Error: Binary not found at $BIN_PATH"
    exit 1
fi
echo "Built binary: $BIN_PATH"
file "$BIN_PATH"

echo "2. Generating classic Launchpad AppIcon.icns..."
rm -rf "$ICONSET_DIR" "$ICNS_PATH"
mkdir -p "$PROJECT_DIR/build"
arch -arm64 swift "$PROJECT_DIR/Scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

echo "3. Assembling ${APP_NAME}.app bundle..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR/Contents/MacOS"
mkdir -p "$BUNDLE_DIR/Contents/Resources"

cp "$BIN_PATH" "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}"
chmod +x "$BUNDLE_DIR/Contents/MacOS/${APP_NAME}"
cp "$ICNS_PATH" "$BUNDLE_DIR/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$BUNDLE_DIR/Contents/PkgInfo"

cat > "$BUNDLE_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleDisplayName</key>
    <string>Launchpad</string>
    <key>CFBundleExecutable</key>
    <string>Launchpad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.custom.launchpad</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Launchpad</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
</dict>
</plist>
EOF

echo "4. Installing to /Applications/${APP_NAME}.app..."
rm -rf "/Applications/${APP_NAME}.app"
cp -R "$BUNDLE_DIR" "/Applications/${APP_NAME}.app"
xattr -cr "/Applications/${APP_NAME}.app"
codesign --force --deep --sign - "/Applications/${APP_NAME}.app"

echo "Done! Installed at /Applications/${APP_NAME}.app"
