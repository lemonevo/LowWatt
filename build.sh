#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="LowWatt"
APP_BUNDLE="${APP_NAME}.app"

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

swiftc -O \
  -sdk "$(xcrun --show-sdk-path)" \
  -target arm64-apple-macosx14.0 \
  -framework AppKit \
  -framework SwiftUI \
  -framework IOKit \
  Sources/LowWatt/*.swift \
  -o "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

if [ -f "Assets/AppIcon.icns" ]; then
  cp "Assets/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

cat << 'EOF' > "${APP_BUNDLE}/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key>
    <string>LowWatt</string>
    <key>CFBundleExecutable</key>
    <string>LowWatt</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lowwatt.app</string>
    <key>CFBundleName</key>
    <string>LowWatt</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
EOF

# Ad-hoc code signature: Apple Silicon requires at least an ad-hoc signature to run.
# `-` = ad-hoc (no certificate needed); --timestamp=none avoids a network round-trip in CI.
codesign --force --deep --sign - --timestamp=none "${APP_BUNDLE}"

echo "Built ${APP_BUNDLE} ($(du -h "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" | awk '{print $1}'))"
