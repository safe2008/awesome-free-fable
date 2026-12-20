#!/usr/bin/env bash
# Start Muse-Glimmer-1.5-30B-GGUF (OpenAI-compatible API at
# http://127.0.0.1:8094/v1), the route behind LiteLLM's muse-glimmer model.
#
#   bash scripts/start-muse.sh [extra server flags...]
#   e.g. CTX=32768 bash scripts/start-muse.sh
#
# Engine: llama-server by default. vLLM cannot load this repo: it is GGUF-only
# (no config.json), so `vllm serve meta-models/Muse-Glimmer-1.5-30B-GGUF` fails
# with "Invalid repository ID or local directory". MUSE_ENGINE=vllm still runs
# vllm serve, for a safetensors checkpoint (set MUSE_MODEL to it).
#
# First run downloads the Q4_K file from Hugging Face into llama.cpp's cache.
# Needs a llama.cpp build with the muse_glimmer arch (build 12977 has it).
# Text only by default: build 12977 cannot load the vision projector (mmproj)
# and exits with "unknown projector type: muse-glimmer-1.5". Set MUSE_VISION=1
# to load it once your llama.cpp supports that projector.
#
# Runs in the foreground; stop it with Ctrl+C.
#
# Env: CTX (context window, default 65536; keep MODEL_CTX for LiteLLM equal),
#      PORT (default 8094), HOST (default 127.0.0.1), SERVED_NAME (default
#      muse-glimmer), MUSE_ENGINE (llamacpp | vllm, default llamacpp),
#      MUSE_REPO (default meta-models/Muse-Glimmer-1.5-30B-GGUF),
#      MUSE_FILE (default Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf),
#      MUSE_VISION (1 = load the mmproj for image input, default off),
#      MUSE_GGUF (path to a local .gguf; used instead of the download),
#      MUSE_MODEL (vllm engine only: repo id or folder).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi

CTX="${CTX:-65536}"
case "$CTX" in
  ''|*[!0-9]*) echo "CTX must be a whole number of tokens, e.g. CTX=131072." >&2; exit 1 ;;
esac
if [ -n "${MODEL_CTX:-}" ] && [ "$MODEL_CTX" != "$CTX" ]; then
  echo "Warning: server CTX=$CTX but LiteLLM advertises MODEL_CTX=$MODEL_CTX." >&2
  echo "         Fix: MODEL_CTX=$CTX bash scripts/setup-litellm.sh" >&2
fi

PORT="${MUSE_PORT:-${PORT:-8094}}"
HOST="${HOST:-127.0.0.1}"
NAME="${SERVED_NAME:-muse-glimmer}"
ENGINE="${MUSE_ENGINE:-llamacpp}"

if command -v lsof >/dev/null 2>&1 && lsof -tiTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Something is already listening on :$PORT. Stop it or set PORT=..." >&2
  exit 1
fi

case "$ENGINE" in
  llamacpp)
    command -v llama-server >/dev/null || { echo "llama-server not found. Install llama.cpp (README, Step 1)." >&2; exit 1; }
    if [ -n "${MUSE_GGUF:-}" ]; then
      [ -f "$MUSE_GGUF" ] || { echo "Missing $MUSE_GGUF" >&2; exit 1; }
      SRC=(-m "$MUSE_GGUF")
    else
      SRC=(-hf "${MUSE_REPO:-meta-models/Muse-Glimmer-1.5-30B-GGUF}" -hff "${MUSE_FILE:-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf}")
    fi
    [ "${MUSE_VISION:-0}" = 1 ] || SRC+=(--no-mmproj)
    echo "Serving Muse-Glimmer with llama-server on http://$HOST:$PORT/v1 (context $CTX)" >&2
    exec llama-server \
      "${SRC[@]}" \
      --alias "$NAME" \
      -c "$CTX" \
      -ngl 999 \
      --jinja \
      --host "$HOST" --port "$PORT" \
      "$@"
    ;;
  vllm)
    command -v vllm >/dev/null || { echo "vllm not found. Install vLLM first." >&2; exit 1; }
    MODEL="${MUSE_MODEL:-meta-models/Muse-Glimmer-1.5-30B}"
    echo "Serving $MODEL with vLLM on http://$HOST:$PORT/v1 (context $CTX)" >&2
    exec vllm serve "$MODEL" \
      --served-model-name "$NAME" \
      --host "$HOST" --port "$PORT" \
      --max-model-len "$CTX" \
      "$@"
    ;;
  *) echo "MUSE_ENGINE must be llamacpp or vllm." >&2; exit 1 ;;
esac
