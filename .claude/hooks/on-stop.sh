#!/bin/bash
# Stop hook: Claude cannot finish while the tests or the build fail.
# Exit codes for Claude Code: 0 - may stop, 2 - keep working, 1 - warn the user and stop.

input="$(cat)"
cd "$(dirname "$0")/../.." || exit 1
OUT="build/check"
LIMIT=3

# Stays off until check.sh has passed once on this machine: old failures are not Claude's task.
[ -f "$OUT/passed" ] || exit 0

# Nothing has changed since the last successful check.
[ "$(bash scripts/check.sh --fingerprint)" = "$(cat "$OUT/passed")" ] && exit 0

# stop_hook_active is true when Claude is already working because of this hook.
attempts=0
if printf '%s' "$input" | grep -qE '"stop_hook_active"[[:space:]]*:[[:space:]]*true'; then
  attempts="$(cat "$OUT/attempts" 2>/dev/null || echo 0)"
fi

result="$(bash scripts/check.sh 2>&1)"
code=$?
[ "$code" -eq 0 ] && { echo 0 > "$OUT/attempts"; exit 0; }

echo "$result" >&2
if [ "$code" -ne 1 ]; then
  echo "Проверка не запустилась, изменения не проверены." >&2
  exit 1
fi
if [ "$attempts" -ge "$LIMIT" ]; then
  echo "Проверка не проходит после $LIMIT попыток исправить. Работа не готова." >&2
  exit 1
fi
echo $((attempts + 1)) > "$OUT/attempts"
echo "Исправь причину. Не удаляй, не отключай и не ослабляй тесты, чтобы проверка прошла. Если тест устарел, остановись на этом и спроси владельца." >&2
exit 2
