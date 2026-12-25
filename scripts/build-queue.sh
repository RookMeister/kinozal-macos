# Sourced by scripts/check.sh and build-mac.sh: builds on this Mac go one at a time. Two at once slow each other down,
# and in one build folder the second fails with "database is locked".
#
# run_in_queue SECONDS COMMAND…  runs the command when its turn comes and returns its exit code; 75 - the turn didn't
# come in SECONDS. The system drops the lock when the command ends, however it ends.
run_in_queue() {
  local seconds=$1 lock="$HOME/Library/Developer/KinoZal-build.lock"
  shift
  export KINOZAL_IN_QUEUE=1
  if [ ! -x /usr/bin/lockf ]; then
    echo "Нет /usr/bin/lockf: сборка идёт без очереди." >&2
    "$@"
    return
  fi
  mkdir -p "$(dirname "$lock")"
  /usr/bin/lockf -k -s -t 0 "$lock" true || echo "Идёт другая сборка КиноЗала, жду очереди." >&2
  /usr/bin/lockf -k -s -t "$seconds" "$lock" "$@"
}
