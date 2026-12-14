#!/usr/bin/env bash
# Start the local server (OpenAI-compatible API + chat UI at http://127.0.0.1:8091)
#   bash scripts/start.sh [QUANT] [ENGRAM] [extra llama-server flags...]
#   e.g. bash scripts/start.sh Q4_K_M q8 --n-cpu-moe 8
# Env: CTX (default 65536), PORT (default 8091), MODELS_DIR (default models)
set -euo pipefail
QUANT="${1:-Q4_K_M}"; ENGRAM="${2:-q8}"; shift $(( $# < 2 ? $# : 2 ))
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

exec llama-server \
  -m "$MODEL" \
  --ple "$PLE" \
  -ot per_layer_token_embd=CPU \
  --alias qwen4-fable \
  -c "${CTX:-65536}" \
  -ngl 999 \
  --jinja \
  --cache-type-k q8_0 --cache-type-v q8_0 \
  --host 127.0.0.1 --port "${PORT:-8091}" \
  "$@"
