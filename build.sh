#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
APP="$PWD/dist/JIAYU 系统监控.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc Sources/*.swift -O -target arm64-apple-macosx14.0 -framework Cocoa -framework SwiftUI -framework IOKit -framework Metal -framework ServiceManagement -o "$APP/Contents/MacOS/JIAYUMonitor"
cp Assets/AppIcon.icns "$APP/Contents/Resources/"
cp ThirdParty/*.txt "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>JIAYUMonitor</string>
<key>CFBundleIdentifier</key><string>studio.jiayu.monitor</string>
<key>CFBundleName</key><string>JIAYU 系统监控</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>1.0.3</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
"$APP/Contents/MacOS/JIAYUMonitor" --self-test
