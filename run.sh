#!/bin/bash
# Builds and starts Stickback without opening Xcode.
# Needs Apple's command line tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build
echo "Checking the rules..."
swiftc -swift-version 5 Stickback/Core.swift Stickback/When.swift Stickback/Words.swift Checks/main.swift -o build/checks
./build/checks

echo "Building..."
app="build/Stickback.app"
mkdir -p "$app/Contents/MacOS"
swiftc -O -whole-module-optimization -swift-version 5 -parse-as-library -module-name Stickback \
  -target "$(uname -m)-apple-macos13.0" Stickback/*.swift -o "$app/Contents/MacOS/Stickback"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Stickback</string>
  <key>CFBundleIdentifier</key><string>in.anandcodes.stickback</string>
  <key>CFBundleName</key><string>Stickback</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - --entitlements Stickback.entitlements "$app"
pkill -x Stickback || true
open "$app"
echo "Running. Look for the arrow icon in the menu bar, then press Option-Space."
