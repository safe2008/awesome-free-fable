#!/usr/bin/env bash
# Start the centillex Thai model (Qwen4-35B-A3B-TH) with llama.cpp's llama-server
# (OpenAI-compatible API + chat UI at http://127.0.0.1:8093), the qwen4-fable-llamacpp
# route behind the LiteLLM gateway.
#
#   bash scripts/start-th.sh [QUANT] [extra llama-server flags...]
#   e.g. bash scripts/start-th.sh Q4_K_M --n-cpu-moe 8
# QUANT: Q4_K_M (default; the only quant the repo ships today)
#
# Unlike the Fable model this is a single self-contained GGUF: no --ple engram
# table. The repo's wisp/vat/activation files are build provenance, already baked
# into the quant.
#
# Needs llama.cpp b12977 or newer (qwen4exp arch support).
#
# Env: CTX (context window, default 65536; raise it for long chats and keep
#      MODEL_CTX in step), PORT (default 8093), HOST (default 127.0.0.1),
#      MODELS_DIR (default models, or MODELS_DIR from the repo's .env file).
#      MODEL_CTX (what LiteLLM advertises) should equal CTX; the script warns
#      when they disagree.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi
QUANT="${1:-Q4_K_M}"; [ "$#" -gt 0 ] && shift
case "$QUANT" in
  Q4_K_M) ;;
  *) echo "Unknown quant: $QUANT. The centillex TH repo ships Q4_K_M only." >&2; exit 1 ;;
esac
CTX="${CTX:-65536}"
case "$CTX" in
  ''|*[!0-9]*) echo "CTX must be a whole number of tokens, e.g. CTX=131072." >&2; exit 1 ;;
esac
# A mismatch here is what makes long chats fail: clients plan for MODEL_CTX
# tokens (configs/litellm.yaml), but this server rejects anything past CTX.
if [ -n "${MODEL_CTX:-}" ] && [ "$MODEL_CTX" != "$CTX" ]; then
  echo "Warning: this server starts with CTX=$CTX but LiteLLM advertises MODEL_CTX=$MODEL_CTX." >&2
  if [ "$CTX" -lt "$MODEL_CTX" ]; then
    echo "         Requests between $CTX and $MODEL_CTX tokens will fail with ContextWindowExceeded." >&2
  else
    echo "         Long chats will be refused above $MODEL_CTX tokens although the server allows $CTX." >&2
  fi
  echo "         Fix: MODEL_CTX=$CTX bash scripts/setup-litellm.sh" >&2
fi
echo "Context window: $CTX tokens. Change it with CTX=... (keep MODEL_CTX in step)." >&2
DIR="${MODELS_DIR:-models}"
MODEL="$DIR/Qwen4-35B-A3B-TH-$QUANT.gguf"
[ -f "$MODEL" ] || { echo "Missing $MODEL. Run: bash scripts/download-th.sh $QUANT" >&2; exit 1; }
command -v llama-server >/dev/null || { echo "llama-server not found. Install llama.cpp (README, Step 1)." >&2; exit 1; }

exec llama-server \
  -m "$MODEL" \
  --alias qwen4-fable \
  -c "$CTX" \
  -ngl 999 \
  --jinja \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --host "${HOST:-127.0.0.1}" --port "${PORT:-8093}" \
  "$@"
