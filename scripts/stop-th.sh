#!/usr/bin/env bash
# Stop only the TH llama-server (port 8093), leaving any other llama-server
# (e.g. the :8092 model) running.
#   bash scripts/stop-th.sh
# Env: PORT (default 8093), WAIT (seconds before force-kill, default 10)
# Unlike scripts/stop.sh this matches by listening port only, never by process
# name, so it never touches the other server.
set -euo pipefail

PORT="${PORT:-8093}"
WAIT="${WAIT:-10}"

command -v lsof >/dev/null 2>&1 || { echo "lsof not found; cannot find the :$PORT server." >&2; exit 1; }
pids="$(lsof -tiTCP:"$PORT" -sTCP:LISTEN 2>/dev/null | xargs 2>/dev/null || true)"
if [ -z "$pids" ]; then
  echo "No server is listening on :$PORT."
  exit 0
fi

echo "Stopping llama-server on :$PORT: $pids"
kill $pids 2>/dev/null || true
for _ in $(seq 1 "$WAIT"); do
  alive=""
  for pid in $pids; do kill -0 "$pid" 2>/dev/null && alive="$alive $pid"; done
  [ -z "$alive" ] && { echo "Stopped."; exit 0; }
  sleep 1
done

echo "Still running, force-killing:$alive"
kill -9 $alive 2>/dev/null || true
echo "Stopped."
