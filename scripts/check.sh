#!/bin/bash
# Runs scripts/tests and builds КиноЗал. Nothing is installed or launched.
# It builds in its own folder: in the one of `build-mac.sh --test` it would fail an install running at the same time.
# Exit codes: 0 - passed, 1 - tests or build failed, 3 - the check could not run.
# Usage: bash scripts/check.sh
#        bash scripts/check.sh --fingerprint   (hash of the checked files, runs nothing)

cd "$(dirname "$0")/.." || exit 3
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
DERIVED=${DERIVED:-$HOME/Library/Developer/KinoZal-check-build}
OUT="build/check"
LOG="$OUT/check.log"

fingerprint() {
  find VideoLib LicensesList VideoLib.xcodeproj/project.pbxproj \
    VideoLib.xcodeproj/project.xcworkspace/xcshareddata scripts/tests \
    -type f ! -name .DS_Store ! -path '*/.build/*' -exec shasum {} + | LC_ALL=C sort | shasum | cut -d' ' -f1
}

if [ "$1" = "--fingerprint" ]; then fingerprint; exit 0; fi

mkdir -p "$OUT" || exit 3
[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ] || { echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: не найден Xcode ($DEVELOPER_DIR)."; exit 3; }

# Taken before the run: edits made while it is running must be checked again.
before="$(fingerprint)"
start=$(date +%s)

# Seconds, so they go first.
if ! bash scripts/tests/run.sh >"$LOG" 2>&1; then
  echo "НЕ ПРОЙДЕНО: тесты (scripts/tests/run.sh)."
  tail -40 "$LOG"
  exit 1
fi
tests="$(tail -1 "$LOG")"

ARCH=$(uname -m)
# The same settings as build-mac.sh --test, so what passes here installs there.
xcodebuild -project VideoLib.xcodeproj -scheme VideoLib -configuration Release \
  -destination "platform=macOS,arch=$ARCH" -derivedDataPath "$DERIVED" \
  PRODUCT_BUNDLE_IDENTIFIER=com.kinozal.mac.test ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  -skipMacroValidation -skipPackagePluginValidation build >"$LOG" 2>&1
code=$?
seconds=$(( $(date +%s) - start ))

if [ "$code" -eq 0 ]; then
  echo "$before" > "$OUT/passed"
  echo "ПРОЙДЕНО за $seconds с. Тесты: $tests. Приложение собирается."
  exit 0
fi

# Not the code's fault: another build is using the folder, or packages could not be downloaded.
if grep -qE 'database is locked|Could not resolve package dependencies' "$LOG"; then
  echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: идёт другая сборка или не скачались пакеты."
  tail -15 "$LOG"
  exit 3
fi

echo "НЕ ПРОЙДЕНО за $seconds с: приложение не собирается."
errors="$(grep -E 'error:' "$LOG" | sort -u | head -30)"
if [ -n "$errors" ]; then printf '%s\n' "$errors"; else tail -40 "$LOG"; fi
echo "Полный вывод: $LOG"
exit 1
