#!/bin/bash
# Turns the app into a disk image people can download and install.
#
#   Packaging/package.sh
#       A test copy for your own Mac. Other Macs will block it.
#
#   SIGN_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=notary Packaging/package.sh
#       The real thing: signed by you and checked by Apple.
#
# One-time setup for the real thing (needs a paid Apple Developer account and Xcode):
#   1. Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application
#   2. security find-identity -v -p codesigning        shows the text for SIGN_ID
#   3. xcrun notarytool store-credentials notary       asks for your Apple ID, team and an app-specific password
set -euo pipefail
cd "$(dirname "$0")/.."

# Edit these when the name changes. BUNDLE_ID must never change after the first sale:
# macOS ties people's saved notes to it.
NAME="${NAME:-Stickback}"
BUNDLE_ID="${BUNDLE_ID:-in.anandcodes.stickback}"
VERSION="${VERSION:-0.1.1}"
BUILD="${BUILD:-1}"            # Raise by one for every copy you give out.
SOURCES="${SOURCES:-Stickback}"
ENTITLEMENTS="${ENTITLEMENTS:-Stickback.entitlements}"
ARCHS="${ARCHS:-arm64 x86_64}" # Apple silicon and Intel.
SIGN_ID="${SIGN_ID:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
NOTARY_KEYCHAIN="${NOTARY_KEYCHAIN:-}" # Only when the login is kept in another keychain, as on GitHub.

fail() { echo "Stopped: $1" >&2; exit 1; }
if [[ -n "$SIGN_ID" ]]; then
  [[ -n "$NOTARY_PROFILE" ]] || fail "set NOTARY_PROFILE too. A signed app that Apple has not checked is still blocked."
  xcrun --find notarytool >/dev/null 2>&1 || fail "notarytool is missing. Install Xcode, open it once, then run: sudo xcode-select -s /Applications/Xcode.app"
fi

work="build/package"
app="$work/$NAME.app"
dmg="build/$NAME-$VERSION.dmg"
rm -rf "$work" "$dmg"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/parts"

echo "1. Checking the rules"
swiftc -swift-version 5 "$SOURCES/Core.swift" "$SOURCES/When.swift" "$SOURCES/Words.swift" Checks/main.swift -o "$work/checks"
"$work/checks"

echo "2. Building for: $ARCHS"
binaries=()
for arch in $ARCHS; do
  swiftc -O -whole-module-optimization -swift-version 5 -parse-as-library -module-name "$NAME" \
    -target "$arch-apple-macos13.0" "$SOURCES"/*.swift -o "$work/parts/$arch" \
    || fail "the $arch build failed. If your Xcode no longer builds for Intel, run with ARCHS=arm64."
  binaries+=("$work/parts/$arch")
done
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/$NAME"

cp Packaging/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist" >/dev/null

echo "3. Signing"
if [[ -n "$SIGN_ID" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" --entitlements "$ENTITLEMENTS" "$app"
else
  codesign --force --sign - --entitlements "$ENTITLEMENTS" "$app"
fi
codesign --verify --strict "$app"

echo "4. Making the disk image"
mkdir "$work/disk"
ditto "$app" "$work/disk/$NAME.app"
ln -s /Applications "$work/disk/Applications"
hdiutil create -quiet -volname "$NAME" -srcfolder "$work/disk" -format UDZO -ov "$dmg"

if [[ -n "$SIGN_ID" ]]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$dmg"
  echo "5. Sending to Apple to be checked. This can take a while."
  keychain_arg=()
  [[ -n "$NOTARY_KEYCHAIN" ]] && keychain_arg=(--keychain "$NOTARY_KEYCHAIN")
  xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" "${keychain_arg[@]}" --wait | tee "$work/notary.txt"
  grep -q "status: Accepted" "$work/notary.txt" \
    || fail "Apple did not accept it. Copy the id above and run: xcrun notarytool log <id> --keychain-profile $NOTARY_PROFILE"
  xcrun stapler staple "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
  echo "Ready to share: $dmg"
else
  echo "Test copy: $dmg"
  echo "Only for this Mac. Set SIGN_ID and NOTARY_PROFILE to make one for other people."
fi
shasum -a 256 "$dmg"
