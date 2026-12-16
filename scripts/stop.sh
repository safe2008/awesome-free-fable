#!/usr/bin/env bash
# Stop the local llama-server (port 8091), the vLLM/8092 server and any vllm
# processes started for this model.
#   bash scripts/stop.sh
# Env: PORTS (default "8091 8092"), WAIT (seconds before force-kill, default 10)
set -euo pipefail

PORTS="${PORTS:-8091 8092}"
WAIT="${WAIT:-10}"
pids=""

add_pid() {
  local pid="$1"
  [ -n "$pid" ] || return 0
  [ "$pid" = "$$" ] && return 0
  kill -0 "$pid" 2>/dev/null || return 0
  case " $pids " in *" $pid "*) return 0 ;; esac
  pids="$pids $pid"
}

# Processes listening on the llama-server / vLLM ports.
if command -v lsof >/dev/null 2>&1; then
  for port in $PORTS; do
    while read -r pid; do add_pid "$pid"; done < <(lsof -tiTCP:"$port" -sTCP:LISTEN 2>/dev/null || true)
  done
fi

# Any remaining server processes, even if not listening yet.
for pat in "llama-server" "vllm.*serve" "/opt/homebrew/bin/vllm"; do
  while read -r pid; do add_pid "$pid"; done < <(pgrep -f "$pat" 2>/dev/null || true)
done

pids="$(echo "$pids" | xargs 2>/dev/null || true)"
if [ -z "$pids" ]; then
  echo "No llama-server or vllm process is running."
  exit 0
fi

echo "Stopping: $pids"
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
