#!/usr/bin/env bash
# Start the second local server (OpenAI-compatible API at http://127.0.0.1:8092),
# normally the vLLM route behind LiteLLM's qwen4-fable-vllm model.
#
# vLLM Metal (vllm-metal 0.34/0.35) cannot load Qwen4-35B-A3B: its GGUF repo has
# no config.json, its venv's Transformers lacks qwen4_moe, its GGUF loader rejects
# the qwen4exp arch, and vLLM has no --ple support for the separate engram table.
# So for this model this script serves the same GGUF + engram files with
# llama-server on port 8092 instead (same API, alias and context as start.sh).
#
#   bash scripts/start-vllm.sh [QUANT] [ENGRAM] [extra llama-server flags...]
#   bash scripts/start-vllm.sh banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF[:QUANT]
#   e.g. bash scripts/start-vllm.sh Q4_K_M q5
# QUANT:  Q8_0, Q6_K, Q4_K_M (default), IQ4_XS, Q3_K_M, IQ2_XS, IQ2_XXS
# ENGRAM: q5 (default), q8, iq4
#
# Any other first argument is passed to `vllm serve` as a MODEL (HF repo id or
# local checkpoint folder), e.g. a safetensors model vLLM Metal supports.
# Env: CTX (context window, default 65536; set CTX=131072 for long chats, each
#      extra token costs KV cache memory), PORT (default 8092), HOST (default
#      127.0.0.1), SERVED_NAME (default qwen4-fable), MODELS_DIR, HF_CONFIG,
#      TOOL_PARSER. MODEL_CTX (what LiteLLM advertises) should equal CTX; the
#      script warns when they disagree.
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

# Checked once. The llama-server route below hands off to scripts/start.sh, which
# runs the same checks itself, so only the real `vllm serve` route calls this.
check_ctx() {
  case "$CTX" in
    ''|*[!0-9]*) echo "CTX must be a whole number of tokens, e.g. CTX=131072." >&2; exit 1 ;;
  esac
  # A mismatch is what makes long chats fail: clients plan for MODEL_CTX tokens.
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
}

HF_REPO="banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF"
QUANT=""
ENGRAM="q5"
if [ "$#" -eq 0 ]; then
  QUANT="Q4_K_M"
else
  case "$1" in
    Q8_0|Q6_K|Q4_K_M|IQ4_XS|Q3_K_M|IQ2_XS|IQ2_XXS)
      QUANT="$1"; shift ;;
    "$HF_REPO"|"https://huggingface.co/$HF_REPO"|"$HF_REPO":*)
      arg="${1#https://huggingface.co/}"
      case "$arg" in
        *:*) QUANT="${arg#*:}" ;;
        *)   QUANT="Q4_K_M" ;;
      esac
      shift ;;
  esac
fi
case "$QUANT" in
  Q8_0|Q6_K|Q4_K_M|IQ4_XS|Q3_K_M|IQ2_XS|IQ2_XXS)
    if [ "$#" -gt 0 ]; then
      case "$1" in
        q8|q5|iq4) ENGRAM="$1"; shift ;;
      esac
    fi
    echo "vLLM Metal cannot load Qwen4-35B-A3B (no config.json, unsupported arch, no --ple); serving with llama-server on port ${PORT:-8092}." >&2
    PORT="${PORT:-8092}" CTX="$CTX" exec bash "$ROOT/scripts/start.sh" "$QUANT" "$ENGRAM" "$@"
    ;;
esac

if [ "$#" -eq 0 ]; then
  echo "Usage: bash scripts/start-vllm.sh [QUANT | MODEL] [ENGRAM] [extra flags...]" >&2
  exit 1
fi
MODEL="$1"
shift
command -v vllm >/dev/null || { echo "vllm not found. Install vLLM (README, Step 1)." >&2; exit 1; }
check_ctx
ARGS=(
  serve "$MODEL"
  --served-model-name "${SERVED_NAME:-qwen4-fable}"
  --host "${HOST:-127.0.0.1}"
  --port "${PORT:-8092}"
  --max-model-len "$CTX"
)
TOOL_PARSER="${TOOL_PARSER-qwen3_xml}"
if [ -n "$TOOL_PARSER" ]; then
  ARGS+=(--enable-auto-tool-choice --tool-call-parser "$TOOL_PARSER")
fi
exec vllm "${ARGS[@]}" "$@"
