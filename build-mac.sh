#!/bin/bash
# Builds КиноЗал for this Mac (Release, only this Mac's architecture, signed to run here) and installs it as
# /Applications/КиноЗал.app.
# Needs Xcode at /Applications/Xcode.app (or DEVELOPER_DIR=…/Contents/Developer); it doesn't have to be the selected
# one. Usage: ./build-mac.sh [--no-launch]
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
LAUNCH=1
for arg in "$@"; do
  case "$arg" in
    --no-launch) LAUNCH=0 ;;
    *) echo "Unknown option: $arg"; exit 2 ;;
  esac
done

DERIVED=${DERIVED:-$HOME/Library/Developer/KinoZal-build}
DEST="/Applications/КиноЗал.app"
# Release is universal (arm64 + x86_64); a local install needs only this Mac's half, twice as fast.
ARCH=$(uname -m)

# One build at a time on this Mac, scripts/check.sh included.
. scripts/build-queue.sh
if [ -z "${KINOZAL_IN_QUEUE:-}" ]; then
  code=0; run_in_queue 1800 bash build-mac.sh "$@" || code=$?
  [ $code != 75 ] || echo "Another build has been running for over 30 minutes, nothing was built."
  exit $code
fi

copy_sources

echo "Building…"
xcodebuild -project "$SRC/VideoLib.xcodeproj" -scheme VideoLib -configuration Release \
  -destination "platform=macOS,arch=$ARCH" -derivedDataPath "$DERIVED" \
  ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  -skipMacroValidation -skipPackagePluginValidation build > "$DERIVED.log" 2>&1 \
  || { grep -E "error:" "$DERIVED.log" | sort -u | head -20; echo "Build failed, log: $DERIVED.log"; exit 1; }

BUILT="$DERIVED/Build/Products/Release/KinoZal.app"
osascript -e "tell application id \"com.kinozal.mac\" to quit" >/dev/null 2>&1 || true
sleep 1

rm -rf "$DEST"
ditto "$BUILT" "$DEST"

# The executable keeps a Latin name (codesign trips over Cyrillic ones); the menu bar shows CFBundleName.
/usr/libexec/PlistBuddy -c "Set :CFBundleName КиноЗал" "$DEST/Contents/Info.plist"
codesign -d --entitlements :- "$BUILT" > "$DERIVED/entitlements.plist" 2>/dev/null
# Signed with this Mac's own development certificate when there is one, so the signature stays the same from build to
# build; ad hoc otherwise. SIGN_IDENTITY=- forces ad-hoc.
SIGN_IDENTITY=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development/ { print $2; exit }')}
SIGN_IDENTITY=${SIGN_IDENTITY:--}
# --generate-entitlement-der as Xcode does: without the DER copy the sandbox ignores the entitlements (no network).
codesign --force --sign "$SIGN_IDENTITY" --generate-entitlement-der --entitlements "$DERIVED/entitlements.plist" "$DEST" 2>/dev/null \
  || codesign --force --sign - --generate-entitlement-der --entitlements "$DERIVED/entitlements.plist" "$DEST"

# Over an older copy the Dock and Finder keep the old icon from their cache: re-register the app so they read the new one.
touch "$DEST"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" >/dev/null 2>&1 || true
# Only the installed app stays on this Mac: the one in the build folder would be a second КиноЗал to open.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$BUILT" >/dev/null 2>&1 || true
rm -rf "$BUILT"

echo "Installed: $DEST"
[ $LAUNCH = 0 ] || open "$DEST"
