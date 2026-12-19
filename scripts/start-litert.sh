#!/usr/bin/env bash
# Start Google's LiteRT-LM OpenAI-compatible server (http://127.0.0.1:9379/v1).
#
#   bash scripts/start-litert.sh [extra litert-lm serve flags...]
#   e.g. bash scripts/start-litert.sh --verbose
#
# litert-lm serve takes no model flag. It serves every model you imported with
# "litert-lm import", and the request's "model" field picks one by its ID
# (see "litert-lm list").
#
# Runs in the foreground; stop it with Ctrl+C or bash scripts/stop-litert.sh.
#
# Env: PORT (default 9379), HOST (default 127.0.0.1),
#      LITERT_CONFIG (custom config.json, default ~/.litert-lm/config.json).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi

PORT="${LITERT_PORT:-${PORT:-9379}}"
HOST="${HOST:-127.0.0.1}"

# "uv tool install" puts litert-lm in ~/.local/bin, which is not always on PATH.
command -v litert-lm >/dev/null || PATH="$HOME/.local/bin:$PATH"
command -v litert-lm >/dev/null || {
  echo "litert-lm not found. Install it: uv tool install litert-lm" >&2; exit 1; }

if command -v lsof >/dev/null 2>&1 && lsof -tiTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Something is already listening on :$PORT. Stop it first: bash scripts/stop-litert.sh" >&2
  exit 1
fi

echo "Imported models (use the ID as the request's \"model\"):" >&2
litert-lm list >&2 || true
echo "Serving on http://$HOST:$PORT/v1" >&2

args=(serve --host "$HOST" --port "$PORT")
[ -n "${LITERT_CONFIG:-}" ] && args+=(--config "$LITERT_CONFIG")
exec litert-lm "${args[@]}" "$@"
