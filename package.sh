#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
./build.sh
STAGE=$(mktemp -d "$PWD/dist/.package.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/root/Applications"
ditto 'dist/JIAYU 系统监控.app' "$STAGE/root/Applications/JIAYU 系统监控.app"
pkgbuild --analyze --root "$STAGE/root" "$STAGE/components.plist"
/usr/libexec/PlistBuddy -c 'Add :0:BundleIsRelocatable bool false' "$STAGE/components.plist"
pkgbuild --root "$STAGE/root" --component-plist "$STAGE/components.plist" --identifier studio.jiayu.monitor.installer --version 1.0.3 --install-location / 'dist/JIAYU-Monitor-1.0.3-arm64.pkg'
pkgutil --expand-full 'dist/JIAYU-Monitor-1.0.3-arm64.pkg' "$STAGE/expanded"
APP="$STAGE/expanded/Payload/Applications/JIAYU 系统监控.app"
codesign --verify --strict "$APP"
"$APP/Contents/MacOS/JIAYUMonitor" --self-test
test -s "$APP/Contents/Resources/AppIcon.icns"
test ! -d "$APP/Contents/Resources/Fonts"
ditto -c -k --sequesterRsrc --keepParent 'dist/JIAYU 系统监控.app' 'dist/JIAYU-Monitor-1.0.3-arm64.zip'
(cd dist && shasum -a 256 JIAYU-Monitor-1.0.3-arm64.pkg JIAYU-Monitor-1.0.3-arm64.zip > SHA256SUMS.txt)
