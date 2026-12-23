#!/bin/sh
# Compile et installe « Vigie IA » dans ~/Applications, puis la lance.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Vigie IA.app"
mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -o build/VigieIA Sources/*.swift -lsqlite3
pkill -x VigieIA 2>/dev/null && sleep 1 || true
cp build/VigieIA "$APP/Contents/MacOS/VigieIA"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Vigie IA</string>
  <key>CFBundleIdentifier</key><string>local.vigie-ia</string>
  <key>CFBundleExecutable</key><string>VigieIA</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
# Les sources voyagent avec l'application pour pouvoir la modifier plus tard.
cp -R Sources build.sh "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1
open "$APP"
echo "Installée et lancée : $APP"
