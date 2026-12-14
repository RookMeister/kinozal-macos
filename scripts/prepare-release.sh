#!/bin/bash
# Gets a release ready on this Mac; GitHub builds and publishes it (.github/workflows/release.yml).
#   1. Write release-notes/<VERSION>.md and commit it.
#   2. scripts/prepare-release.sh VERSION — sets the project to VERSION with the next build number (the one Sparkle
#      compares), commits «КиноЗал VERSION» and tags it vVERSION. Nothing leaves this Mac.
#   3. git push origin main vVERSION — the tag starts the build on GitHub: DMG, signed update, feed, release.
set -euo pipefail
cd "$(dirname "$0")/.."

PBX=VideoLib.xcodeproj/project.pbxproj
die() { printf '✗ %s\n' "$*" >&2; exit 1; }

VERSION=${1:-}
[[ $VERSION =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || die "usage: scripts/prepare-release.sh VERSION  (like 1.0.2)"
[ -f "release-notes/$VERSION.md" ] || die "release-notes/$VERSION.md is missing (the release text)"
[ -z "$(git status --porcelain)" ] || die "uncommitted changes: commit them first (the notes too)"
git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null && die "tag v$VERSION already exists"

BUILD=$(( $(sed -nE 's/.*CURRENT_PROJECT_VERSION = ([0-9]+);.*/\1/p' "$PBX" | sort -n | tail -1) + 1 ))
sed -i '' -E "s/MARKETING_VERSION = [^;]+;/MARKETING_VERSION = $VERSION;/; s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $BUILD;/" "$PBX"
[ "$(grep -c "CURRENT_PROJECT_VERSION = $BUILD;" "$PBX")" = 2 ] && [ "$(grep -c "MARKETING_VERSION = $VERSION;" "$PBX")" = 2 ] \
  || { git checkout -- "$PBX"; die "couldn't set the version in $PBX"; }

git add "$PBX"
git commit -q -m "КиноЗал $VERSION"
git tag -a "v$VERSION" -m "КиноЗал $VERSION"
echo "✓ КиноЗал $VERSION ($BUILD), tag v$VERSION. To build and publish it on GitHub:"
echo "  git push origin main v$VERSION"
