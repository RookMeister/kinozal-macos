#!/bin/bash
# Builds КиноЗал for this Mac (Release, only this Mac's architecture, signed to run here) and installs it as
# /Applications/КиноЗал.app.
# Needs Xcode at /Applications/Xcode.app (or DEVELOPER_DIR=…/Contents/Developer); it doesn't have to be the selected
# one. Usage: ./build-mac.sh [--test] [--no-launch]
#   --test  «КиноЗал Тест» (com.kinozal.mac.test) in /Applications beside the main app, for trying changes out: its
#           own settings, sign-in, history, MyShows token and downloads folder. The main app is left as it is (it's
#           updated from the GitHub releases).
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
TEST=0; LAUNCH=1
for arg in "$@"; do
  case "$arg" in
    --test) TEST=1 ;;
    --no-launch) LAUNCH=0 ;;
    *) echo "Unknown option: $arg"; exit 2 ;;
  esac
done

if [ $TEST = 1 ]; then
  DERIVED=${DERIVED:-$HOME/Library/Developer/KinoZal-test-build}
  APP_ID=com.kinozal.mac.test
  APP_NAME="КиноЗал Тест"
else
  DERIVED=${DERIVED:-$HOME/Library/Developer/KinoZal-build}
  APP_ID=com.kinozal.mac
  APP_NAME="КиноЗал"
fi
DEST="/Applications/$APP_NAME.app"
# Release is universal (arm64 + x86_64); a local install needs only this Mac's half, twice as fast.
ARCH=$(uname -m)

# One build at a time on this Mac, scripts/check.sh included.
if [ -z "${KINOZAL_IN_QUEUE:-}" ]; then
  . scripts/build-queue.sh
  code=0; run_in_queue 1800 bash build-mac.sh "$@" || code=$?
  [ $code != 75 ] || echo "Another build has been running for over 30 minutes, nothing was built."
  exit $code
fi

echo "Building…"
xcodebuild -project VideoLib.xcodeproj -scheme VideoLib -configuration Release \
  -destination "platform=macOS,arch=$ARCH" -derivedDataPath "$DERIVED" \
  PRODUCT_BUNDLE_IDENTIFIER=$APP_ID ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  -skipMacroValidation -skipPackagePluginValidation build > "$DERIVED.log" 2>&1 \
  || { grep -E "error:" "$DERIVED.log" | sort -u | head -20; echo "Build failed, log: $DERIVED.log"; exit 1; }

BUILT="$DERIVED/Build/Products/Release/KinoZal.app"
osascript -e "tell application id \"$APP_ID\" to quit" >/dev/null 2>&1 || true
sleep 1

rm -rf "$DEST"
ditto "$BUILT" "$DEST"

# The executable keeps a Latin name (codesign trips over Cyrillic ones); the menu bar shows CFBundleName.
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$DEST/Contents/Info.plist"
if [ $TEST = 1 ]; then
  # The name shown in the Dock, the menu bar and Finder, in every language the app has.
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$DEST/Contents/Info.plist"
  for strings in "$DEST"/Contents/Resources/*.lproj/InfoPlist.strings; do
    [ -f "$strings" ] || continue
    plutil -replace CFBundleName -string "$APP_NAME" "$strings"
    plutil -replace CFBundleDisplayName -string "$APP_NAME" "$strings"
  done
  # No update feed: a public release must never replace the test app with the main one.
  /usr/libexec/PlistBuddy -c "Set :SUFeedURL ''" -c "Set :SUEnableAutomaticChecks false" "$DEST/Contents/Info.plist"
fi
codesign -d --entitlements :- "$BUILT" > "$DERIVED/entitlements.plist" 2>/dev/null
# Signed with this Mac's own development certificate when there is one, so the signature stays the same from build to
# build; ad hoc otherwise. SIGN_IDENTITY=- forces ad-hoc.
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
[ $LAUNCH = 0 ] || open "$DEST"
