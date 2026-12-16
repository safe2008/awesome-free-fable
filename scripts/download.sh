#!/usr/bin/env bash
# Download the model file and the engram table into the models folder
#   bash scripts/download.sh [QUANT] [ENGRAM]
#   QUANT : Q8_0 | Q6_K | Q4_K_M (default) | IQ4_XS | Q3_K_M | IQ2_XS | IQ2_XXS
#   ENGRAM: q8 (default, 21.8 GB) | q5 (15.4 GB) | iq4 (11.5 GB)
# Re-run the same command to resume a stopped download.
# Env: MODELS_DIR (default models, or MODELS_DIR from the repo's .env file)
# Very slow transfer? Prefix the command with HF_HUB_DISABLE_XET=1 to use plain HTTP.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi
QUANT="${1:-Q4_K_M}"
ENGRAM="${2:-q8}"
DIR="${MODELS_DIR:-models}"
REPO="banyohavlusu23/Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF"

case "$QUANT" in Q8_0|Q6_K|Q4_K_M|IQ4_XS|Q3_K_M|IQ2_XS|IQ2_XXS) ;; *) echo "Unknown quant: $QUANT" >&2; exit 1;; esac
command -v hf >/dev/null || { echo "hf not found. Run: pip install -U huggingface_hub" >&2; exit 1; }
mkdir -p "$DIR"

echo "==> 1/2 model file ($QUANT)"
hf download "$REPO" "Qwen4-35B-A3B-Fable-5-Coding-Distilled-GGUF-$QUANT.gguf" --local-dir "$DIR"

echo "==> 2/2 engram table ($ENGRAM)"
case "$ENGRAM" in
  q8)  hf download banyohavlusu23/Qwen4-35B-A3B-PLE-Q8_0-GGUF Qwen4-35B-A3B-PLE-Q8_0.gguf --local-dir "$DIR" ;;
  q5)  hf download unsloth/Qwen4-35B-A3B-GGUF engram/Qwen4-35B-A3B-engram-Q5_1.gguf_file --local-dir "$DIR" ;;
  iq4) hf download unsloth/Qwen4-35B-A3B-GGUF engram/Qwen4-35B-A3B-engram-IQ4_NL.gguf_file --local-dir "$DIR" ;;
  *)   echo "Unknown engram: $ENGRAM (use q8, q5 or iq4)" >&2; exit 1 ;;
esac
echo "Done. Next: bash scripts/start.sh $QUANT $ENGRAM"
