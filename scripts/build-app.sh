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
<key>NSCalendarsFullAccessUsageDescription</key><string>Agenda shows your calendar events beside the actions due each day. They are only read.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Your reminders are shown beside your actions, and you can tick them off. They stay in Reminders.</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>local.na-viewer.search</string>
<key>CFBundleURLSchemes</key><array><string>naviewer-search</string></array>
</dict><dict>
<key>CFBundleURLName</key><string>local.na-viewer.item</string>
<key>CFBundleURLSchemes</key><array><string>naviewer</string></array>
</dict></array>
</dict></plist>
PLIST
# macOS ties permissions such as calendar access to the signature. A certificate keeps it the same from build to build;
# without one ("-") macOS asks again after each. SIGN_IDENTITY overrides the choice.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development:/ { print $2; exit }')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
