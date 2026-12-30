#!/usr/bin/env bash
# Set up the LiteLLM proxy (Docker quickstart stack: gateway + Postgres + Admin UI)
# and route it to the local runtimes:
#   qwen4-fable-llamacpp -> LLAMACPP_API_BASE (default http://host.docker.internal:8093/v1)
#   qwen4-fable-vllm     -> VLLM_API_BASE     (default http://host.docker.internal:8092/v1)
#   qwen4-fable-litert   -> LITERT_API_BASE   (default http://host.docker.internal:9379/v1)
#   muse-glimmer         -> MUSE_API_BASE   (default http://host.docker.internal:8094/v1)
#   qwen4-coder-ollama   -> OLLAMA_API_BASE (default http://host.docker.internal:11434/v1)
#
#   bash scripts/setup-litellm.sh [up|status|logs|down|restart]   (default: up)
#
# Env: LITELLM_DIR (default <repo>/litellm), LITELLM_PORT (default 4000),
#      LLAMACPP_API_BASE, LLAMACPP_API_KEY, VLLM_API_BASE, VLLM_API_KEY,
#      LITERT_API_BASE, LITERT_API_KEY,
#      LITERT_MODEL (LiteRT-LM model ID from "litert-lm list", default qwen4-q4),
#      MODEL_CTX (context window advertised to clients; default CTX or 65536),
#      MODEL_MAX_OUTPUT (reserved output tokens, default 8192)
# Files in LITELLM_DIR: config.yaml, docker-compose.quickstart.yml,
# docker-compose.litellm.yml, .env (random master/salt keys; keep .env).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi
ACTION="${1:-up}"
case "$ACTION" in up|status|logs|down|restart) ;; *) echo "Usage: bash scripts/setup-litellm.sh [up|status|logs|down|restart]" >&2; exit 1;; esac
DIR="${LITELLM_DIR:-$ROOT/litellm}"
QUICKSTART_URL="https://raw.githubusercontent.com/BerriAI/litellm/main/litellm/deploy/docker/docker-compose.quickstart.yml"
COMPOSE=(docker compose -f docker-compose.quickstart.yml -f docker-compose.litellm.yml)

command -v docker >/dev/null || { echo "docker not found. Install Docker Desktop (or Docker Engine + Compose v2)." >&2; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "docker compose v2 not found." >&2; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker daemon is not running. Start it with: bash scripts/docker.sh start" >&2; exit 1; }

if [ "$ACTION" != up ]; then
  [ -f "$DIR/.env" ] || { echo "LiteLLM is not set up yet. Run: bash scripts/setup-litellm.sh" >&2; exit 1; }
  cd "$DIR"
  case "$ACTION" in
    status)  "${COMPOSE[@]}" ps ;;
    logs)    "${COMPOSE[@]}" logs -f litellm ;;
    down)    "${COMPOSE[@]}" down ;;
    restart) "${COMPOSE[@]}" restart ;;
  esac
  exit 0
fi

mkdir -p "$DIR"
MODEL_CTX="${MODEL_CTX:-${CTX:-65536}}"
MODEL_MAX_OUTPUT="${MODEL_MAX_OUTPUT:-8192}"
case "$MODEL_CTX$MODEL_MAX_OUTPUT" in *[!0-9]*|'') echo "MODEL_CTX and MODEL_MAX_OUTPUT must be numbers of tokens." >&2; exit 1 ;; esac
LITERT_MODEL="${LITERT_MODEL:-qwen4-q4}"
case "$LITERT_MODEL" in ''|*[!A-Za-z0-9._-]*) echo "LITERT_MODEL must be a model ID from \"litert-lm list\" (letters, digits, . _ -)." >&2; exit 1 ;; esac
# The backend's single -c window holds input + output together, so advertise
# max_input_tokens = MODEL_CTX - MODEL_MAX_OUTPUT. Clients then leave room to
# generate instead of filling the window with the prompt and failing mid-stream.
MODEL_MAX_INPUT=$((MODEL_CTX - MODEL_MAX_OUTPUT))
if [ "$MODEL_MAX_INPUT" -le 0 ]; then
  echo "MODEL_MAX_OUTPUT ($MODEL_MAX_OUTPUT) must be smaller than MODEL_CTX ($MODEL_CTX)." >&2
  exit 1
fi
# Fill in the context window so clients see the same limit the servers were started with.
sed -e "s/__MODEL_CTX__/$MODEL_CTX/g" -e "s/__MODEL_MAX_OUTPUT__/$MODEL_MAX_OUTPUT/g" \
  -e "s/__MODEL_MAX_INPUT__/$MODEL_MAX_INPUT/g" -e "s/__LITERT_MODEL__/$LITERT_MODEL/g" \
  "$ROOT/configs/litellm.yaml" > "$DIR/config.yaml"
cp "$ROOT/configs/litellm.compose.yml" "$DIR/docker-compose.litellm.yml"
if [ ! -f "$DIR/docker-compose.quickstart.yml" ]; then
  command -v curl >/dev/null || { echo "curl not found." >&2; exit 1; }
  curl -fsSL "$QUICKSTART_URL" -o "$DIR/docker-compose.quickstart.yml"
fi
if [ ! -f "$DIR/.env" ]; then
  command -v openssl >/dev/null || { echo "openssl not found." >&2; exit 1; }
  umask 077
  {
    printf 'LITELLM_MASTER_KEY=sk-%s\n' "$(openssl rand -hex 32)"
    printf 'LITELLM_SALT_KEY=sk-%s\n' "$(openssl rand -hex 32)"
    printf 'POSTGRES_PASSWORD=%s\n' "$(openssl rand -hex 24)"
    printf 'LITELLM_BIND=127.0.0.1:\n'
    printf 'LITELLM_PORT=%s\n' "${LITELLM_PORT:-4000}"
    printf 'LLAMACPP_API_BASE=%s\n' "${LLAMACPP_API_BASE:-http://host.docker.internal:8093/v1}"
    printf 'LLAMACPP_API_KEY=%s\n' "${LLAMACPP_API_KEY:-none}"
    printf 'VLLM_API_BASE=%s\n' "${VLLM_API_BASE:-http://host.docker.internal:8092/v1}"
    printf 'VLLM_API_KEY=%s\n' "${VLLM_API_KEY:-none}"
  } > "$DIR/.env"
fi
# Add the LiteRT-LM keys to a .env written before LiteRT support.
grep -q '^LITERT_API_BASE=' "$DIR/.env" || \
  printf 'LITERT_API_BASE=%s\n' "${LITERT_API_BASE:-http://host.docker.internal:9379/v1}" >> "$DIR/.env"
grep -q '^LITERT_API_KEY=' "$DIR/.env" || \
  printf 'LITERT_API_KEY=%s\n' "${LITERT_API_KEY:-none}" >> "$DIR/.env"
# Add the Muse-Glimmer keys to a .env written before Muse support.
grep -q '^MUSE_API_BASE=' "$DIR/.env" || \
  printf 'MUSE_API_BASE=%s\n' "${MUSE_API_BASE:-http://host.docker.internal:8094/v1}" >> "$DIR/.env"
grep -q '^MUSE_API_KEY=' "$DIR/.env" || \
  printf 'MUSE_API_KEY=%s\n' "${MUSE_API_KEY:-none}" >> "$DIR/.env"
# Add the Ollama keys to a .env written before the Ollama route.
grep -q '^OLLAMA_API_BASE=' "$DIR/.env" || \
  printf 'OLLAMA_API_BASE=%s\n' "${OLLAMA_API_BASE:-http://host.docker.internal:11434/v1}" >> "$DIR/.env"
grep -q '^OLLAMA_API_KEY=' "$DIR/.env" || \
  printf 'OLLAMA_API_KEY=%s\n' "${OLLAMA_API_KEY:-none}" >> "$DIR/.env"
cd "$DIR"
"${COMPOSE[@]}" up -d
PORT="$(sed -n 's/^LITELLM_PORT=//p' .env | tail -1)"
echo
echo "LiteLLM is starting."
echo "  Admin UI : http://127.0.0.1:${PORT:-4000}/ui  (username: admin, password: LITELLM_MASTER_KEY in $DIR/.env)"
echo "  API      : http://127.0.0.1:${PORT:-4000}/v1"
echo "  Models   : qwen4-fable-llamacpp (start with: bash scripts/start-th.sh, :8093)"
echo "             qwen4-fable-vllm     (start with: bash scripts/start-vllm.sh, :8092)"
echo "             muse-glimmer         (start with: bash scripts/start-muse.sh, :8094)"
echo "             qwen4-coder-ollama   (ollama pull mannix/qwen4-27b-a3b-coder:latest; Ollama on :11434)"
echo "             cyber-th-ollama      (ollama pull hf.co/centillex/Qwen4-35B-A3B-Cyber-TH-GGUF:Q4_K_M; Ollama on :11434)"
echo "             qwen4-fable-litert   (start with: bash scripts/start-litert.sh, :9379; model ${LITERT_MODEL})"
echo "  Context  : the models advertise ${MODEL_CTX} tokens; start each server with the same CTX"
echo "             (CTX=${MODEL_CTX} bash scripts/start-vllm.sh)"
echo "  Logs     : bash scripts/setup-litellm.sh logs"
