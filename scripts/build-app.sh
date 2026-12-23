#!/bin/sh
# Builds dist/NA Viewer.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product NAViewer
APP="dist/NA Viewer.app"
rm -rf "$APP" .build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/NAViewer" "$APP/Contents/MacOS/NAViewer"
swift scripts/icon.swift .build/AppIcon.iconset
iconutil -c icns .build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.na-viewer</string>
<key>CFBundleName</key><string>NA Viewer</string>
<key>CFBundleExecutable</key><string>NAViewer</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>local.na-viewer.search</string>
<key>CFBundleURLSchemes</key><array><string>naviewer-search</string></array>
</dict></array>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP"
