#!/usr/bin/env bash
# AI Control — a local model-switching gateway for Ollama, with the LiteLLM
# Admin UI. It runs the LiteLLM Docker quickstart stack (gateway + Postgres +
# Admin UI) and routes a single "auto-agent" endpoint to two local Ollama
# models through a complexity router: a fast MoE executor and a deep reasoner.
#
#   bash scripts/setup-ai-control.sh [up|status|logs|down|restart]   (default: up)
#
# This is a separate stack from the Fable gateway (scripts/setup-litellm.sh):
# its own directory, its own Postgres, and its own port (4100 by default), so
# both can run at the same time.
#
# Env (override as needed):
#   AI_CONTROL_DIR    - stack directory.        Default: <repo>/ai-control
#   LITELLM_PORT      - host port for UI + API. Default: 4100
#   OLLAMA_API_BASE   - Ollama URL as seen from inside the container.
#                       Default: http://host.docker.internal:11434
#   OLLAMA_HOST_URL   - Ollama URL as seen from this host (for install/serve/pull).
#                       Default: http://127.0.0.1:11434
#   PULL_MODELS       - "1" to pull FAST_MODEL and DEEP_MODEL if missing.
#                       Default: 0 (just warns; the models are large).
#   FAST_MODEL        - Ollama tag for SIMPLE/MEDIUM tiers.
#                       Default: eriktonon/qwen3.6-moe-uncensored:35b-a3b
#   DEEP_MODEL        - Ollama tag for COMPLEX/REASONING tiers.
#                       Default: qwen3.8:27b-nvfp4
#   FABLE_MODEL       - Ollama tag exposed as the directly-callable "fable-coder"
#                       model. Default: mannix/qwen4-27b-a3b-coder:latest.
#   NUM_CTX           - context window Ollama allocates per request.
#                       Default: MODEL_CTX or CTX from .env, else 32768.
#   OLLAMA_MODELS_DIR - on-disk model store for the Ollama tuning agent.
#                       Default: /Volumes/LLM_DRIVE/ollama_models
#   SETUP_OLLAMA_ENV  - "1" (default) writes & loads the Ollama tuning LaunchAgent;
#                       "0" to skip it.
#   LENS              - "1" (default) connects the gateway to the running LiteLLM
#                       Lens stack (traces in http://127.0.0.1:4318/ui); "0" to skip.
#   LENS_GATEWAY_ENV  - Lens gateway env to reuse.
#                       Default: <repo>/litellm/lens-gateway.env
#   LENS_NETWORK      - Docker network of the Lens stack. Default: lens_default
#
# Files in AI_CONTROL_DIR: config.yaml, docker-compose.quickstart.yml,
# docker-compose.ai-control.yml, lens-gateway.env (copy of the Lens env), .env (random master/salt/postgres keys; keep .env).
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
case "$ACTION" in
  up|status|logs|down|restart) ;;
  *) echo "Usage: bash scripts/setup-ai-control.sh [up|status|logs|down|restart]" >&2; exit 1;;
esac

DIR="${AI_CONTROL_DIR:-$ROOT/ai-control}"
LITELLM_PORT="${LITELLM_PORT:-4100}"
OLLAMA_API_BASE="${OLLAMA_API_BASE:-http://host.docker.internal:11434}"
OLLAMA_HOST_URL="${OLLAMA_HOST_URL:-http://127.0.0.1:11434}"
PULL_MODELS="${PULL_MODELS:-0}"
FAST_MODEL="${FAST_MODEL:-eriktonon/qwen3.6-moe-uncensored:35b-a3b}"
DEEP_MODEL="${DEEP_MODEL:-qwen3.8:27b-nvfp4}"
FABLE_MODEL="${FABLE_MODEL:-mannix/qwen4-27b-a3b-coder:latest}"
NUM_CTX="${NUM_CTX:-${MODEL_CTX:-${CTX:-32768}}}"
OLLAMA_MODELS_DIR="${OLLAMA_MODELS_DIR:-/Volumes/LLM_DRIVE/ollama_models}"
SETUP_OLLAMA_ENV="${SETUP_OLLAMA_ENV:-1}"
LENS="${LENS:-1}"
LENS_GATEWAY_ENV="${LENS_GATEWAY_ENV:-$ROOT/litellm/lens-gateway.env}"
LENS_NETWORK="${LENS_NETWORK:-lens_default}"
# Pin the LiteLLM image by tag + digest (digest is the multi-arch index for this
# tag). This release supports auto_router. To bump: docker buildx imagetools
# inspect docker.litellm.ai/berriai/litellm:<tag>  and copy the Digest.
LITELLM_IMAGE="docker.litellm.ai/berriai/litellm:v1.114.2@sha256:bbd6a42197374609fba9da8ca2e4a48d96cae2c60662d94ecd4627fe3481bec3"
QUICKSTART_URL="https://raw.githubusercontent.com/BerriAI/litellm/main/litellm/deploy/docker/docker-compose.quickstart.yml"
COMPOSE=(docker compose -p ai-control -f docker-compose.quickstart.yml -f docker-compose.ai-control.yml)

# Install Ollama if missing, start its server, and pull the router models.
# Idempotent: skips install when present and serve when already reachable.
setup_ollama() {
  # Let the CLI talk to the same server the host URL points at.
  export OLLAMA_HOST="$OLLAMA_HOST_URL"

  if ! command -v ollama >/dev/null 2>&1; then
    if command -v brew >/dev/null 2>&1; then
      echo "Installing Ollama via Homebrew..."
      brew install ollama
    else
      echo "[ERROR] Ollama is not installed and Homebrew was not found." >&2
      echo "        Install it from https://ollama.com/download, then re-run." >&2
      exit 1
    fi
  fi

  if ! curl -sf "${OLLAMA_HOST_URL}/api/tags" >/dev/null 2>&1; then
    echo "Starting the Ollama server..."
    if [ -d "/Applications/Ollama.app" ]; then
      open -a Ollama
    else
      nohup ollama serve >"${TMPDIR:-/tmp}/ai-control-ollama.log" 2>&1 &
    fi
    for _ in $(seq 1 30); do
      curl -sf "${OLLAMA_HOST_URL}/api/tags" >/dev/null 2>&1 && break
      sleep 1
    done
  fi
  curl -sf "${OLLAMA_HOST_URL}/api/tags" >/dev/null 2>&1 \
    || echo "[WARN] Ollama is not reachable at ${OLLAMA_HOST_URL}; the gateway will fail until it is up."

  # Pull the router models when asked; otherwise warn about any that are missing.
  INSTALLED_MODELS="$(ollama list 2>/dev/null | awk 'NR>1{print $1}')"
  for m in "$FAST_MODEL" "$DEEP_MODEL" "$FABLE_MODEL"; do
    grep -qx "$m" <<<"$INSTALLED_MODELS" && continue
    if [ "$PULL_MODELS" = "1" ]; then
      echo "Pulling Ollama model: $m"
      ollama pull "$m" || echo "[WARN] Failed to pull $m (check the tag: ollama list)."
    else
      echo "[WARN] Ollama model not found: $m  (pull it: ollama pull $m, or set PULL_MODELS=1, or set FAST_MODEL/DEEP_MODEL)"
    fi
  done
}

command -v docker >/dev/null || { echo "docker not found. Install Docker Desktop (or Docker Engine + Compose v2)." >&2; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "docker compose v2 not found." >&2; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker daemon is not running. Start Docker Desktop first." >&2; exit 1; }

if [ "$ACTION" != up ]; then
  [ -f "$DIR/.env" ] || { echo "AI Control is not set up yet. Run: bash scripts/setup-ai-control.sh" >&2; exit 1; }
  cd "$DIR"
  case "$ACTION" in
    status)  "${COMPOSE[@]}" ps ;;
    logs)    "${COMPOSE[@]}" logs -f litellm ;;
    down)    "${COMPOSE[@]}" down ;;
    restart) "${COMPOSE[@]}" restart ;;
  esac
  exit 0
fi

# Retire the old native (launchd/venv) LiteLLM job from the earlier version of
# this script, if it is still loaded. AI Control runs in Docker now, and the old
# job would otherwise fight for a port.
GUI_DOMAIN="gui/$(id -u)"
OLD_LITELLM_PLIST="${HOME}/Library/LaunchAgents/com.local.litellm.plist"
if [ -f "$OLD_LITELLM_PLIST" ]; then
  launchctl bootout "$GUI_DOMAIN" "$OLD_LITELLM_PLIST" >/dev/null 2>&1 || true
  rm -f "$OLD_LITELLM_PLIST"
  echo "Removed the old native LiteLLM LaunchAgent (com.local.litellm); AI Control runs in Docker now."
fi

mkdir -p "$DIR"

# Optional: Ollama host tuning (one model loaded at a time, flash attention, q8 KV cache).
if [ "$SETUP_OLLAMA_ENV" = "1" ]; then
  LAUNCH_AGENTS_DIR="${HOME}/Library/LaunchAgents"
  OLLAMA_PLIST="${LAUNCH_AGENTS_DIR}/com.user.ollama-env.plist"
  mkdir -p "$LAUNCH_AGENTS_DIR"
  [ -d "/Volumes/LLM_DRIVE" ] && mkdir -p "$OLLAMA_MODELS_DIR"
  cat > "$OLLAMA_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.user.ollama-env</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>-c</string>
    <string>launchctl setenv OLLAMA_FLASH_ATTENTION 1 &amp;&amp; launchctl setenv OLLAMA_KV_CACHE_TYPE q8_0 &amp;&amp; launchctl setenv OLLAMA_MAX_LOADED_MODELS 1 &amp;&amp; launchctl setenv OLLAMA_NUM_PARALLEL 1 &amp;&amp; launchctl setenv OLLAMA_KEEP_ALIVE 10m &amp;&amp; launchctl setenv OLLAMA_MODELS ${OLLAMA_MODELS_DIR}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
EOF
  plutil -lint "$OLLAMA_PLIST" >/dev/null
  launchctl bootout "$GUI_DOMAIN" "$OLLAMA_PLIST" >/dev/null 2>&1 || true
  launchctl bootstrap "$GUI_DOMAIN" "$OLLAMA_PLIST"
  echo "Loaded Ollama tuning LaunchAgent (restart Ollama once to pick up the new env)."
fi

# Install/start Ollama and pull the router models.
setup_ollama

# LiteLLM router config: one auto-agent endpoint over a fast and a deep Ollama model.
cat > "$DIR/config.yaml" <<EOF
model_list:
  # Fast MoE executor (default for repo exploration & multi-turn tool loops)
  - model_name: fast-executor
    litellm_params:
      model: ollama_chat/${FAST_MODEL}
      api_base: ${OLLAMA_API_BASE}
      num_ctx: ${NUM_CTX}
      keep_alive: 10m

  # Deep dense reasoner (architecture, security audits & complex debugging)
  - model_name: deep-reasoner
    litellm_params:
      model: ollama_chat/${DEEP_MODEL}
      api_base: ${OLLAMA_API_BASE}
      num_ctx: ${NUM_CTX}
      keep_alive: 10m

  # Fable coding model, callable directly by name (not through the router)
  - model_name: fable-coder
    litellm_params:
      model: ollama_chat/${FABLE_MODEL}
      api_base: ${OLLAMA_API_BASE}
      num_ctx: ${NUM_CTX}
      keep_alive: 10m

  # Single auto-router endpoint your agent calls
  - model_name: auto-agent
    litellm_params:
      model: auto_router/complexity_router
      complexity_router_default_model: fast-executor
      complexity_router_config:
        tiers:
          SIMPLE: fast-executor
          MEDIUM: fast-executor
          COMPLEX: deep-reasoner
          REASONING: deep-reasoner
        classifier_type: heuristic
        keyword_tier_rules:
          - keywords: ["hi", "hello", "grep", "ls", "read file", "typo", "rename", "format"]
            tier: SIMPLE
          - keywords: ["architect", "security audit", "race condition", "refactor", "root cause", "exploit", "terraform", "iam", "debug"]
            tier: REASONING

litellm_settings:
  drop_params: true
  request_timeout: 300
  set_verbose: false
EOF

# Compose override: pin the image, mount config.yaml, let the gateway reach
# Ollama on the host. The quickstart stack already supplies Postgres, the
# Admin UI, DATABASE_URL and STORE_MODEL_IN_DB.
cat > "$DIR/docker-compose.ai-control.yml" <<EOF
# Compose override for the AI Control stack (LiteLLM quickstart + Postgres + UI).
services:
  litellm:
    image: ${LITELLM_IMAGE}
    # Listen on LITELLM_PORT inside the container too, so other containers on the
    # Lens network reach this gateway at http://litellm:${LITELLM_PORT} (Lens
    # model gateway URL), not only the host at 127.0.0.1:${LITELLM_PORT}.
    # One worker: this is a single-user local gateway, so no Redis is needed. With
    # several workers, rate limits, budgets and cache state are per worker and the
    # Admin UI warns "No Redis configured".
    command: ["--config", "/app/config.yaml", "--port", "${LITELLM_PORT}", "--num_workers", "1"]
    ports: !override
      - "\${LITELLM_BIND:-}\${LITELLM_PORT:-${LITELLM_PORT}}:${LITELLM_PORT}"
    volumes:
      - ./config.yaml:/app/config.yaml:ro
    environment:
      OLLAMA_API_BASE: ${OLLAMA_API_BASE}
    extra_hosts:
      - "host.docker.internal:host-gateway"
EOF

# LiteLLM Lens (tracing UI): reuse the Lens stack that litellm/lens already runs
# for the Fable gateway. Copy its gateway env (mode 600) and join its network.
# Skipped, with a note, when Lens is off or not running.
LENS_ON=0
if [ "$LENS" = "1" ]; then
  if [ ! -f "$LENS_GATEWAY_ENV" ]; then
    echo "[WARN] Lens env not found: $LENS_GATEWAY_ENV (set up Lens for the Fable gateway first, or set LENS_GATEWAY_ENV). Skipping Lens."
  elif ! docker network inspect "$LENS_NETWORK" >/dev/null 2>&1; then
    echo "[WARN] Docker network '$LENS_NETWORK' not found: start Lens first (cd litellm/lens && docker compose up -d). Skipping Lens."
  else
    LENS_ON=1
    ( umask 077; cp "$LENS_GATEWAY_ENV" "$DIR/lens-gateway.env" )
    chmod 600 "$DIR/lens-gateway.env"
    cat >> "$DIR/docker-compose.ai-control.yml" <<EOF
    env_file:
      - lens-gateway.env
    networks: [default, lens]

networks:
  lens:
    name: ${LENS_NETWORK}
    external: true
EOF
  fi
fi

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
    printf 'LITELLM_PORT=%s\n' "$LITELLM_PORT"
  } > "$DIR/.env"
fi

cd "$DIR"
"${COMPOSE[@]}" up -d
PORT="$(sed -n 's/^LITELLM_PORT=//p' .env | tail -1)"
echo
echo "AI Control is starting (LiteLLM + Postgres + Admin UI, in Docker)."
echo "  Admin UI : http://127.0.0.1:${PORT:-4100}/ui  (username: admin, password: LITELLM_MASTER_KEY in $DIR/.env)"
echo "  API      : http://127.0.0.1:${PORT:-4100}/v1"
echo "  Endpoint : set your agent's model to  auto-agent"
echo "  Router   : ${FAST_MODEL}  (fast)  ->  ${DEEP_MODEL}  (deep)"
echo "  Ollama   : reached at ${OLLAMA_API_BASE}; keep Ollama running on the host"
if [ "$LENS_ON" = "1" ]; then
  echo "  Lens     : connected to the shared Lens stack (traces: http://127.0.0.1:4318/ui)"
fi
echo "  Logs     : bash scripts/setup-ai-control.sh logs"
echo
echo "Point an agent at AI Control:"
echo "  export OPENAI_BASE_URL=http://127.0.0.1:${PORT:-4100}/v1"
echo "  export OPENAI_API_KEY=\$(sed -n 's/^LITELLM_MASTER_KEY=//p' $DIR/.env)"
echo "  # then set the model to: auto-agent"
