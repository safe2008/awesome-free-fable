#!/usr/bin/env bash
# Download the centillex Thai model (Qwen4-35B-A3B-TH) GGUF into the models folder
#   bash scripts/download-th.sh [QUANT]
#   QUANT: Q4_K_M (default; the only quant the repo ships today)
# Re-run the same command to resume a stopped download.
# A single self-contained GGUF: no engram table (unlike the Fable model). The
# repo's wisp/vat/activation files are build provenance, not needed to run.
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
DIR="${MODELS_DIR:-models}"
REPO="centillex/Qwen4-35B-A3B-TH-GGUF"

case "$QUANT" in Q4_K_M) ;; *) echo "Unknown quant: $QUANT. The centillex TH repo ships Q4_K_M only." >&2; exit 1;; esac
command -v hf >/dev/null || { echo "hf not found. Run: pip install -U huggingface_hub" >&2; exit 1; }
mkdir -p "$DIR"

echo "==> model file ($QUANT, 36 GB)"
hf download "$REPO" "Qwen4-35B-A3B-TH-$QUANT.gguf" --local-dir "$DIR"
hf download "$REPO" "Qwen4-35B-A3B-TH-$QUANT.gguf.sha256" --local-dir "$DIR"
echo "Done. Next: bash scripts/start-th.sh $QUANT"
