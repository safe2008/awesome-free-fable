#!/usr/bin/env bash
# Start the local server (OpenAI-compatible API + chat UI at http://127.0.0.1:8091)
#   bash scripts/start.sh [QUANT] [ENGRAM] [extra llama-server flags...]
#   e.g. bash scripts/start.sh Q4_K_M q8 --n-cpu-moe 8
# Env: CTX (context window, default 65536; raise it for long chats and keep
#      MODEL_CTX in step), PORT (default 8091), MODELS_DIR (default models, or
#      MODELS_DIR from the repo's .env file), MTP (set MTP=0 to turn off
#      draft-mtp speculative decoding; it needs a GGUF with MTP heads)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi
QUANT="${1:-Q4_K_M}"; ENGRAM="${2:-q8}"; shift $(( $# < 2 ? $# : 2 ))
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
MODEL="$DIR/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-$QUANT.gguf"
case "$ENGRAM" in
  q8)  PLE="$DIR/Qwen4-35B-A3B-PLE-Q8_0.gguf" ;;
  q5)  PLE="$DIR/engram/Qwen4-35B-A3B-engram-Q5_1.gguf_file" ;;
  iq4) PLE="$DIR/engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file" ;;
  *)   echo "Unknown engram: $ENGRAM" >&2; exit 1 ;;
esac
for f in "$MODEL" "$PLE"; do [ -f "$f" ] || { echo "Missing $f. Run: bash scripts/download.sh $QUANT $ENGRAM" >&2; exit 1; }; done
command -v llama-server >/dev/null || { echo "llama-server not found. Install llama.cpp (README, Step 1)." >&2; exit 1; }

SPEC=()
[ "${MTP:-1}" = "0" ] || SPEC=(--spec-type draft-mtp --spec-draft-n-max 3)

exec llama-server \
  -m "$MODEL" \
  --ple "$PLE" \
  -ot per_layer_token_embd=CPU \
  --alias qwen4-fable \
  -c "$CTX" \
  -np 1 \
  -ngl 999 --split-mode layer \
  -fa on \
  --jinja \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 \
  ${SPEC[@]+"${SPEC[@]}"} \
  --host 127.0.0.1 --port "${PORT:-8091}" \
  "$@"
