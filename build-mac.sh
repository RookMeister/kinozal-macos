#!/bin/bash
# Builds КиноЗал for this Mac (Release, only this Mac's architecture, signed to run here) and installs it as
# /Applications/КиноЗал.app.
# Needs Xcode at /Applications/Xcode.app (or DEVELOPER_DIR=…/Contents/Developer); it doesn't have to be the selected
# one. Usage: ./build-mac.sh [--no-launch]
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
DERIVED=${DERIVED:-$HOME/Library/Developer/KinoZal-build}
APP_ID=com.kinozal.mac
DEST="/Applications/КиноЗал.app"
# Release is universal (arm64 + x86_64); a local install needs only this Mac's half, twice as fast.
ARCH=$(uname -m)

echo "Building…"
xcodebuild -project VideoLib.xcodeproj -scheme VideoLib -configuration Release \
  -destination "platform=macOS,arch=$ARCH" -derivedDataPath "$DERIVED" \
  ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  -skipMacroValidation -skipPackagePluginValidation build > "$DERIVED.log" 2>&1 \
  || { grep -E "error:" "$DERIVED.log" | sort -u | head -20; echo "Build failed, log: $DERIVED.log"; exit 1; }

BUILT="$DERIVED/Build/Products/Release/KinoZal.app"
osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
sleep 1

rm -rf "$DEST"
ditto "$BUILT" "$DEST"

# The executable keeps a Latin name (codesign trips over Cyrillic ones); the menu bar shows CFBundleName.
/usr/libexec/PlistBuddy -c "Set :CFBundleName КиноЗал" "$DEST/Contents/Info.plist"
codesign -d --entitlements :- "$BUILT" > "$DERIVED/entitlements.plist" 2>/dev/null
# Signed with this Mac's own development certificate when there is one: the signature then stays the same from build to
# build, so the keychain's «Разрешать всегда» for the MyShows token holds. An ad-hoc signature is new every build and
# the keychain asks again after each install. SIGN_IDENTITY=- forces ad-hoc.
SIGN_IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development/ { print $2; exit }')}
SIGN_IDENTITY=${SIGN_IDENTITY:--}
# --generate-entitlement-der as Xcode does: without the DER copy the sandbox ignores the entitlements (no network).
codesign --force --sign "$SIGN_IDENTITY" --generate-entitlement-der --entitlements "$DERIVED/entitlements.plist" "$DEST" 2>/dev/null \
  || codesign --force --sign - --generate-entitlement-der --entitlements "$DERIVED/entitlements.plist" "$DEST"

# Russian whatever the system's first language is (the app has its own strings in Russian).
PREFS="$HOME/Library/Containers/$APP_ID/Data/Library/Preferences/$APP_ID"
# With a stable signature macOS guards the app's container from other programs: there the write can be refused (the
# setting is already in place from an earlier install), which isn't a reason to stop.
if [ -d "$(dirname "$PREFS")" ]; then
  defaults write "$PREFS" AppleLanguages -array ru 2>/dev/null || true
else
  defaults write "$APP_ID" AppleLanguages -array ru
fi

# Over an older copy the Dock and Finder keep the old icon from their cache: re-register the app so they read the new one.
touch "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true

echo "Installed: $DEST"
[ "${1:-}" = "--no-launch" ] || open "$DEST"
