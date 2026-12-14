#!/bin/bash
# Builds a public release of КиноЗал: one universal app (Apple Silicon + Intel, signed ad hoc, Russian everywhere),
# in build/release/<VERSION>/:
#   KinoZal.dmg            what people download; the same name in every release, so
#                          releases/latest/download/KinoZal.dmg always gets the newest one
#   KinoZal-<VERSION>.zip  the Sparkle update (only with an update key, see below)
#   appcast.xml            the update feed, uploaded with the release: the app asks
#                          releases/latest/download/appcast.xml (AppLinks.appcast)
#   aria2-<v>.tar.xz       aria2's source (GPL), as the license asks
# It publishes nothing: at the end it prints the `gh release create` command to run yourself.
#
# Usage: scripts/release.sh VERSION [--no-updates] [--ci]
#   VERSION       1.0.0, 1.1.0… (MARKETING_VERSION). The build number (CFBundleVersion, the one Sparkle compares) goes
#                 up by one from the project's.
#   --no-updates  No Sparkle key, zip or feed: just the DMG. Copies built this way never look for updates. Also what
#                 a run without a key in Info.plist does (with a warning).
#   --ci          What GitHub Actions runs on a pushed tag vVERSION (.github/workflows/release.yml): the version and
#                 build are already in the tagged commit (scripts/prepare-release.sh put them there) and are taken as
#                 they are; the update is signed with the key in $SPARKLE_ED_KEY (the repository's secret, as
#                 `generate_keys -x` writes it) instead of the keychain; at the end the release is published with gh.
#
# Once, to turn automatic updates on (optional; until then people update by downloading the new DMG):
#   1. Run this script once (the Sparkle tools come with the packages), then make the key:
#        BIN=/tmp/kinozal-release/dd/SourcePackages/artifacts/sparkle/Sparkle/bin
#        "$BIN/generate_keys" --account kinozal     # keeps the private key in the login keychain, prints the public one
#   2. In VideoLib/Resources/Info.plist put the printed key into SUPublicEDKey and AppLinks.appcast's address into
#      SUFeedURL. Back the private key up offline (losing it strands every install):
#        "$BIN/generate_keys" --account kinozal -x /Volumes/<encrypted volume>/kinozal-ed25519.priv
#      Never put that file, or any *.priv / *.p12, inside this folder.
#
# Before each release write release-notes/<VERSION>.md: the GitHub release text and Sparkle's «what's new».
#
# The app is built from a copy of the repository's files at a neutral path (BUILD_ROOT): Swift writes source paths
# (#filePath) into the binary, and a build from the home folder would publish your user name.
#
# Env overrides: BUILD_ROOT (default /tmp/kinozal-release), DERIVED (default $BUILD_ROOT/dd), OUT_ROOT (default
# build/release), DEVELOPER_DIR.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="КиноЗал"
PRODUCT=KinoZal
BUNDLE_ID=com.kinozal.mac
KEY_ACCOUNT=kinozal
PBX=VideoLib.xcodeproj/project.pbxproj
PLIST=VideoLib/Resources/Info.plist
LINKS=VideoLib/Core/AppLinks.swift
KEY_PLACEHOLDER=SPARKLE_PUBLIC_KEY_PLACEHOLDER

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
BUILD_ROOT=${BUILD_ROOT:-/tmp/kinozal-release}
DERIVED=${DERIVED:-$BUILD_ROOT/dd}
SRC="$BUILD_ROOT/src"

step() { printf '\n→ %s\n' "$*"; }
die() { printf '✗ %s\n' "$*" >&2; exit 1; }
warn() { printf '! %s\n' "$*" >&2; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2" 2>/dev/null || true; }
link() { sed -nE "s/^[[:space:]]*static let $1 = URL\(string: \"([^\"]*)\"\)!.*/\1/p" "$LINKS" | head -1; }

VERSION=${1:-}
UPDATES=true
CI_MODE=false
for arg in "${@:2}"; do
  case "$arg" in
    --no-updates) UPDATES=false ;;
    --ci) CI_MODE=true ;;
    *) die "unknown option: $arg" ;;
  esac
done
[[ $VERSION =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || die "usage: scripts/release.sh VERSION [--no-updates]  (VERSION like 1.0.0)"

OUT_ROOT=${OUT_ROOT:-build/release}
OUT="$OUT_ROOT/$VERSION"
NOTES="release-notes/$VERSION.md"

# ── 0. Preconditions ────────────────────────────────────────────────────────────────────────────────────────────
step "Checking links, key and notes"

REPO_URL=$(link repository)
APPCAST_URL=$(link appcast)
[[ $REPO_URL == https://github.com/* ]] || die "AppLinks.repository isn't a github.com address"
SLUG=${REPO_URL#https://github.com/}
[ -f "$NOTES" ] || die "$NOTES is missing (the release text)"

ED_KEY=$(plist SUPublicEDKey "$PLIST")
FEED_URL=$(plist SUFeedURL "$PLIST")
if $UPDATES && { [ -z "$ED_KEY" ] || [ "$ED_KEY" = "$KEY_PLACEHOLDER" ]; }; then
  warn "no update key in Info.plist: building without updates (see the header of this script)"
  UPDATES=false
fi
if $UPDATES; then
  [ "$FEED_URL" = "$APPCAST_URL" ] || die "Info.plist SUFeedURL isn't AppLinks.appcast ($APPCAST_URL)"
fi

# The public app carries no site address: people type it in at first launch.
grep -Eq 'static let mirror\b.*example\.invalid' VideoLib/Core/Const.swift || die "Const.mirror must stay the placeholder address"

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "not a git checkout"
DIRTY=$(git status --porcelain -- . ":(exclude)$PBX")
[ -z "$DIRTY" ] || die "uncommitted changes would ship without being in the tag; commit them first:"$'\n'"$DIRTY"
if $CI_MODE; then
  [ "$(git rev-parse "refs/tags/v$VERSION^{commit}" 2>/dev/null)" = "$(git rev-parse HEAD)" ] || die "HEAD isn't the tag v$VERSION"
else
  git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && die "tag v$VERSION already exists"
fi

# aria2's source (GPL): the tarball scripts/aria2/build.sh built the bundled aria2c from.
ARIA2_VERSION=$(sed -n 's/^VERSION=//p' scripts/aria2/build.sh)
ARIA2_SHA=$(sed -n 's/^SHA256=//p' scripts/aria2/build.sh)
ARIA2_TARBALL="aria2-$ARIA2_VERSION.tar.xz"
if [ ! -f "build/aria2/$ARIA2_TARBALL" ]; then
  mkdir -p build/aria2
  curl -fL --retry 3 -o "build/aria2/$ARIA2_TARBALL.part" \
    "https://github.com/aria2/aria2/releases/download/release-$ARIA2_VERSION/$ARIA2_TARBALL" \
    && mv "build/aria2/$ARIA2_TARBALL.part" "build/aria2/$ARIA2_TARBALL" || die "couldn't download $ARIA2_TARBALL"
fi
echo "$ARIA2_SHA  build/aria2/$ARIA2_TARBALL" | shasum -a 256 -c - >/dev/null || die "build/aria2/$ARIA2_TARBALL doesn't match scripts/aria2/build.sh"

CUR_BUILD=$(sed -nE 's/.*CURRENT_PROJECT_VERSION = ([0-9]+);.*/\1/p' "$PBX" | sort -n | tail -1)
CUR_VERSION=$(sed -nE 's/.*MARKETING_VERSION = ([^;]+);.*/\1/p' "$PBX" | head -1)
# The first release keeps the project's build; every later one goes up by one.
if $CI_MODE; then
  # Set and committed by scripts/prepare-release.sh.
  [ "$CUR_VERSION" = "$VERSION" ] || die "the tagged project is $CUR_VERSION, not $VERSION: run scripts/prepare-release.sh"
  BUILD=$CUR_BUILD
elif git tag -l 'v*' | grep -q .; then BUILD=$((CUR_BUILD + 1)); else BUILD=$CUR_BUILD; fi
echo "  version $VERSION, build $BUILD (project: $CUR_VERSION, $CUR_BUILD); updates: $UPDATES"

rm -rf "$OUT"
mkdir -p "$OUT/stage" "$OUT/updates"
LOG="$OUT/build.log"

step "Resolving packages"
rm -rf "$DERIVED/SourcePackages"
xcodebuild -resolvePackageDependencies -project VideoLib.xcodeproj -scheme VideoLib -derivedDataPath "$DERIVED" > "$LOG" 2>&1 \
  || { tail -20 "$LOG"; die "package resolution failed, log: $LOG"; }

BIN="$DERIVED/SourcePackages/artifacts/sparkle/Sparkle/bin"
if $UPDATES; then
  for tool in generate_keys generate_appcast sign_update; do [ -x "$BIN/$tool" ] || die "Sparkle's $tool isn't in $BIN"; done
  if $CI_MODE; then
    [ -n "${SPARKLE_ED_KEY:-}" ] || die "SPARKLE_ED_KEY is empty: add the repository secret (see .github/workflows/release.yml)"
    KEY_FILE=$(mktemp "${RUNNER_TEMP:-/tmp}/ed-key.XXXXXX")
    trap 'rm -f "$KEY_FILE"' EXIT
    printf '%s' "$SPARKLE_ED_KEY" > "$KEY_FILE"
    SIGNING=(--ed-key-file "$KEY_FILE")
  else
    KEYCHAIN_KEY=$("$BIN/generate_keys" --account "$KEY_ACCOUNT" -p 2>/dev/null) || die "no update key in the keychain for --account $KEY_ACCOUNT"
    [ "$KEYCHAIN_KEY" = "$ED_KEY" ] || die "Info.plist SUPublicEDKey isn't the keychain's key for --account $KEY_ACCOUNT"
    SIGNING=(--account "$KEY_ACCOUNT")
  fi
fi

# ── 1. Version ──────────────────────────────────────────────────────────────────────────────────────────────────
step "Setting the project to $VERSION ($BUILD)"
$CI_MODE || sed -i '' -E "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $VERSION;/; s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $BUILD;/" "$PBX"
[ "$(grep -c "CURRENT_PROJECT_VERSION = $BUILD;" "$PBX")" = 2 ] && [ "$(grep -c "MARKETING_VERSION = $VERSION;" "$PBX")" = 2 ] \
  || die "couldn't set the version in $PBX"

# ── 2. Build: universal, Release, ad hoc ────────────────────────────────────────────────────────────────────────
step "Building (Release, arm64 + x86_64; a few minutes)"
rm -rf "$SRC"
mkdir -p "$SRC"
git ls-files -co --exclude-standard -z \
  | while IFS= read -r -d '' f; do if [ -e "$f" ] || [ -L "$f" ]; then printf '%s\0' "$f"; fi; done \
  | rsync -a --from0 --files-from=- ./ "$SRC/" || die "copying the sources to $SRC failed"
xcodebuild -project "$SRC/VideoLib.xcodeproj" -scheme VideoLib -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$DERIVED" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  -skipMacroValidation -skipPackagePluginValidation clean build >> "$LOG" 2>&1 \
  || { grep -E "error:" "$LOG" | sort -u | head -20; die "build failed, log: $LOG"; }

BUILT="$DERIVED/Build/Products/Release/$PRODUCT.app"
[ -d "$BUILT" ] || die "no $BUILT"
HOME_PATHS=$(strings -a "$BUILT/Contents/MacOS/$PRODUCT" | grep -cF "$HOME/" || true)
[ "$HOME_PATHS" = 0 ] || die "the binary carries $HOME_PATHS paths from the home folder: set BUILD_ROOT outside $HOME"

# ── 3. Stage: Russian only, signature ───────────────────────────────────────────────────────────────────────────
step "Staging $APP_NAME.app"
APP="$OUT/stage/$APP_NAME.app"
ditto "$BUILT" "$APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleDevelopmentRegion ru" "$APP/Contents/Info.plist"
[ -d "$APP/Contents/Resources/ru.lproj" ] || die "the build has no ru.lproj"
find "$APP/Contents/Resources" -maxdepth 1 -name '*.lproj' ! -name 'ru.lproj' ! -name 'Base.lproj' -exec rm -rf {} +
xattr -cr "$APP"

codesign -d --entitlements - --xml "$BUILT" > "$OUT/entitlements.plist" 2>/dev/null
grep -q "$BUNDLE_ID-spks" "$OUT/entitlements.plist" || die "the built app lacks Sparkle's mach-lookup entitlements"
grep -q 'com.apple.security.app-sandbox' "$OUT/entitlements.plist" || die "the built app isn't sandboxed"
grep -q 'get-task-allow' "$OUT/entitlements.plist" && die "the built app is debuggable (get-task-allow): not a Release build?"
codesign --force --sign - --generate-entitlement-der --entitlements "$OUT/entitlements.plist" "$APP"
codesign --verify --deep --strict "$APP" || die "the signature doesn't verify"

info() { plist "$1" "$APP/Contents/Info.plist"; }
[ "$(info CFBundleShortVersionString)" = "$VERSION" ] || die "CFBundleShortVersionString isn't $VERSION"
[ "$(info CFBundleVersion)" = "$BUILD" ] || die "CFBundleVersion isn't $BUILD"
ARCHS_BUILT=$(lipo -archs "$APP/Contents/MacOS/$PRODUCT")
[[ $ARCHS_BUILT == *arm64* && $ARCHS_BUILT == *x86_64* ]] || die "not universal: $ARCHS_BUILT"
for ARIA2 in "$APP/Contents/Resources/aria2c-arm64" "$APP/Contents/Resources/aria2c-x86_64"; do
  NAME=$(basename "$ARIA2")
  [ -f "$ARIA2" ] || die "$NAME is missing"
  SUM=$(shasum -a 256 "$ARIA2" | cut -d' ' -f1)
  grep -qF "$SUM  $NAME" scripts/aria2/SHA256SUMS || die "$NAME isn't the build recorded in scripts/aria2/SHA256SUMS"
done
echo "  $ARCHS_BUILT, $VERSION ($BUILD), signed ad hoc, verified"

# ── 4. The Sparkle update and its feed ──────────────────────────────────────────────────────────────────────────
ZIP_NAME="$PRODUCT-$VERSION.zip"
if $UPDATES; then
  step "Packing and signing the update"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/updates/$ZIP_NAME"
  cp "$NOTES" "$OUT/updates/$PRODUCT-$VERSION.md"
  # The feed keeps the earlier items: start from the one attached to the latest release, if any.
  curl -fsL "$APPCAST_URL" -o "$OUT/updates/appcast.xml" 2>/dev/null || rm -f "$OUT/updates/appcast.xml"
  "$BIN/generate_appcast" "${SIGNING[@]}" \
    --download-url-prefix "$REPO_URL/releases/download/v$VERSION/" --link "$REPO_URL" \
    --embed-release-notes --maximum-deltas 0 -o "$OUT/updates/appcast.xml" "$OUT/updates" || die "generate_appcast failed"
  grep -q "<sparkle:version>$BUILD</sparkle:version>" "$OUT/updates/appcast.xml" || die "the feed has no item for build $BUILD"
  # The signature must check out against the app's own public key, or no install would take the update.
  SIGNATURE=$(sed -nE "/<sparkle:version>$BUILD</,/enclosure/ s/.*sparkle:edSignature=\"([^\"]+)\".*/\1/p" "$OUT/updates/appcast.xml" | head -1)
  [ -n "$SIGNATURE" ] || die "the feed's item for build $BUILD has no signature"
  swift scripts/verify-update.swift "$ED_KEY" "$SIGNATURE" "$OUT/updates/$ZIP_NAME" \
    || die "the update isn't signed with the key in Info.plist (SUPublicEDKey): installs would refuse it"
  mv "$OUT/updates/$ZIP_NAME" "$OUT/updates/appcast.xml" "$OUT/"
fi
rm -rf "$OUT/updates"

# ── 5. The DMG ──────────────────────────────────────────────────────────────────────────────────────────────────
step "Making the DMG"
DMG_NAME="$PRODUCT.dmg"
DMG="$OUT/$DMG_NAME"
ln -s /Applications "$OUT/stage/Программы"
hdiutil create -volname "$APP_NAME" -srcfolder "$OUT/stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >> "$LOG" 2>&1 \
  || die "hdiutil create failed, log: $LOG"
rm -f "$OUT/stage/Программы"
hdiutil verify "$DMG" >> "$LOG" 2>&1 || die "the DMG doesn't verify"

cp "build/aria2/$ARIA2_TARBALL" "$OUT/$ARIA2_TARBALL"
FILES=("$DMG_NAME" "$ARIA2_TARBALL")
$UPDATES && FILES+=("$ZIP_NAME" appcast.xml)

step "Done: $OUT"
printf '  %s\n' "${FILES[@]}"

if $CI_MODE; then
  step "Publishing the release v$VERSION"
  PATHS=()
  for f in "${FILES[@]}"; do PATHS+=("$OUT/$f"); done
  gh release create "v$VERSION" --repo "$SLUG" --verify-tag --title "$APP_NAME $VERSION" --notes-file "$NOTES" "${PATHS[@]}" \
    || die "gh release create failed"
  exit 0
fi

ASSETS=""
for f in "${FILES[@]}"; do ASSETS+=" \"$OUT/$f\""; done

cat <<EOF

Nothing was published. Next:
  1. Commit the version and tag it:
     git add $PBX && git commit -m "$APP_NAME $VERSION" && git tag v$VERSION
  2. Push and create the release with its files:
     git push && git push origin v$VERSION
     gh release create v$VERSION --repo $SLUG --title "$APP_NAME $VERSION" --notes-file $NOTES$ASSETS
EOF
