#!/bin/bash
# Runs scripts/tests and builds КиноЗал. Nothing is installed or launched.
# It builds in its own folder: in the one of `build-mac.sh --test` it would fail an install running at the same time.
# Exit codes: 0 - passed, 1 - tests or build failed, 3 - the check could not run.
# Usage: bash scripts/check.sh                 (Debug: after an edit only what changed is compiled, seconds)
#        bash scripts/check.sh --release       (Release, as people get it: the whole app is compiled again, minutes;
#                                               GitHub runs this on every push)
#        bash scripts/check.sh --fingerprint   (hash of the checked files, runs nothing)

cd "$(dirname "$0")/.." || exit 3
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
DERIVED=${DERIVED:-$HOME/Library/Developer/KinoZal-check-build}
SRC="$HOME/Library/Developer/KinoZal-check-src"
OUT="build/check"
LOG="$OUT/check.log"

fingerprint() {
  find VideoLib LicensesList VideoLib.xcodeproj/project.pbxproj \
    VideoLib.xcodeproj/project.xcworkspace/xcshareddata scripts/tests \
    -type f ! -name .DS_Store ! -path '*/.build/*' -exec shasum {} + | LC_ALL=C sort | shasum | cut -d' ' -f1
}

CONFIGURATION=Debug
case "$1" in
  "") ;;
  --release) CONFIGURATION=Release ;;
  --fingerprint) fingerprint; exit 0 ;;
  *) echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: неизвестный параметр $1."; exit 3 ;;
esac

mkdir -p "$OUT" || exit 3
[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ] || { echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: не найден Xcode ($DEVELOPER_DIR)."; exit 3; }

# One build at a time on this Mac. The wait and the check together fit into the Stop hook's 15 minutes.
if [ -z "$KINOZAL_IN_QUEUE" ]; then
  . scripts/build-queue.sh
  run_in_queue 600 bash scripts/check.sh "$@"
  code=$?
  [ "$code" -eq 75 ] || exit "$code"
  echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: другая сборка идёт дольше 10 минут."
  exit 3
fi

# Taken before the run: edits made while it is running must be checked again.
before="$(fingerprint)"
start=$(date +%s)

# Everything is built from one folder, wherever this copy of the repository is: Xcode builds all the packages again
# (minutes) when the sources' folder changes. Files are compared by content and keep their dates when they are the same.
if ! { mkdir -p "$SRC" && rsync -rlpc --delete --exclude=.DS_Store --exclude=.build --exclude=xcuserdata \
  VideoLib LicensesList VideoLib.xcodeproj scripts "$SRC/"; } >"$LOG" 2>&1; then
  echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: исходники не скопировались в $SRC."
  tail -15 "$LOG"
  exit 3
fi

# Seconds, so they go first.
if ! bash "$SRC/scripts/tests/run.sh" >"$LOG" 2>&1; then
  echo "НЕ ПРОЙДЕНО: тесты (scripts/tests/run.sh)."
  tail -40 "$LOG"
  exit 1
fi
tests="$(tail -1 "$LOG")"

ARCH=$(uname -m)
# With --release the same settings as build-mac.sh --test, so what passes here installs there.
xcodebuild -project "$SRC/VideoLib.xcodeproj" -scheme VideoLib -configuration "$CONFIGURATION" \
  -destination "platform=macOS,arch=$ARCH" -derivedDataPath "$DERIVED" \
  PRODUCT_BUNDLE_IDENTIFIER=com.kinozal.mac.test ARCHS="$ARCH" ONLY_ACTIVE_ARCH=YES \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  -skipMacroValidation -skipPackagePluginValidation build >"$LOG" 2>&1
code=$?
seconds=$(( $(date +%s) - start ))

if [ "$code" -eq 0 ]; then
  echo "$before" > "$OUT/passed"
  echo "ПРОЙДЕНО за $seconds с. Тесты: $tests. Приложение собирается ($CONFIGURATION)."
  exit 0
fi

# Not the code's fault: another build is using the folder, or packages could not be downloaded.
if grep -qE 'database is locked|Could not resolve package dependencies' "$LOG"; then
  echo "ПРОВЕРКА НЕ ЗАПУЩЕНА: идёт другая сборка или не скачались пакеты."
  tail -15 "$LOG"
  exit 3
fi

echo "НЕ ПРОЙДЕНО за $seconds с: приложение не собирается."
# The paths as they are in this copy, not in the one that was built.
errors="$(grep -E 'error:' "$LOG" | sed "s|$SRC/||g" | sort -u | head -30)"
if [ -n "$errors" ]; then printf '%s\n' "$errors"; else tail -40 "$LOG"; fi
echo "Полный вывод: $LOG"
exit 1
