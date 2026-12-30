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
#   CYBER_MODEL       - Ollama tag exposed as the directly-callable "cyber-th"
#                       model. Default: hf.co/centillex/Qwen4-35B-A3B-Cyber-TH-GGUF:Q4_K_M.
#   NUM_CTX           - context window Ollama allocates per request.
#                       Default: MODEL_CTX or CTX from .env, else 32768.
#   OLLAMA_MODELS_DIR - on-disk model store for the Ollama tuning agent.
#                       Default: /Volumes/LLM_DRIVE/ollama_models
#   SETUP_OLLAMA_ENV  - "1" (default) writes & loads the Ollama tuning LaunchAgent;
#                       "0" to skip it.
#   LENS              - "1" (default) runs LiteLLM Lens (tracing UI at
#                       http://localhost:4318/ui/) in this same Compose project and
#                       connects it to the gateway at http://litellm:<LITELLM_PORT>;
#                       "0" to leave it out. Needs Docker Compose 2.24 or newer.
#   AI_CONTROL_ADMIN_EMAIL    - Admin UI sign-in, created on the first run.
#                               Default: admin@ai-control.local
#   AI_CONTROL_ADMIN_PASSWORD - its first password. Default: random, saved in
#                               AI_CONTROL_DIR/.env. Sign-in with the master key is
#                               turned off once this account works.
#
# Files in AI_CONTROL_DIR: config.yaml, docker-compose.quickstart.yml,
# docker-compose.ai-control.yml, lens/compose.yaml, lens/.env (Lens secrets; keep it),
# lens-gateway.env (made from lens/.env), .env (random master/salt/postgres keys; keep .env).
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
CYBER_MODEL="${CYBER_MODEL:-hf.co/centillex/Qwen4-35B-A3B-Cyber-TH-GGUF:Q4_K_M}"
NUM_CTX="${NUM_CTX:-${MODEL_CTX:-${CTX:-32768}}}"
OLLAMA_MODELS_DIR="${OLLAMA_MODELS_DIR:-/Volumes/LLM_DRIVE/ollama_models}"
SETUP_OLLAMA_ENV="${SETUP_OLLAMA_ENV:-1}"
LENS="${LENS:-1}"
LENS_DIR="$DIR/lens"
# Pin the LiteLLM image by tag + digest (digest is the multi-arch index for this
# tag). This release supports auto_router. To bump: docker buildx imagetools
# inspect docker.litellm.ai/berriai/litellm:<tag>  and copy the Digest.
LITELLM_IMAGE="docker.litellm.ai/berriai/litellm:v1.115.0@sha256:e7e3b13ef924bde5a1a9fde2650ff309b778fe154e2a6b0d4816910af8c216b8"
QUICKSTART_URL="https://raw.githubusercontent.com/BerriAI/litellm/main/litellm/deploy/docker/docker-compose.quickstart.yml"
LENS_COMPOSE_URL="https://raw.githubusercontent.com/BerriAI/lens/main/deploy/lens/compose.yaml"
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
  for m in "$FAST_MODEL" "$DEEP_MODEL" "$FABLE_MODEL" "$CYBER_MODEL"; do
    grep -qx "$m" <<<"$INSTALLED_MODELS" && continue
    if [ "$PULL_MODELS" = "1" ]; then
      echo "Pulling Ollama model: $m"
      ollama pull "$m" || echo "[WARN] Failed to pull $m (check the tag: ollama list)."
    else
      echo "[WARN] Ollama model not found: $m  (pull it: ollama pull $m, or set PULL_MODELS=1, or set FAST_MODEL/DEEP_MODEL)"
    fi
  done
}

# Last value of KEY ($1) in an env file ($2); empty if the file or key is missing.
env_value() {
  [ -f "$2" ] || return 0
  sed -n "s/^$1=//p" "$2" | tail -1
}

# Set KEY ($1) to VALUE ($2) in an env file ($3), replacing any earlier value.
set_env_value() {
  local tmp="$3.tmp"
  ( umask 077; { grep -v "^$1=" "$3" || true; printf '%s=%s\n' "$1" "$2"; } > "$tmp" ) && mv "$tmp" "$3"
}

# Lens on its own, but in the AI Control project so it owns the same volumes.
lens_compose() {
  ( cd "$LENS_DIR" && docker compose -p ai-control -f compose.yaml "$@" )
}

# Earlier versions used a separate Lens stack (project "lens", litellm/lens).
# Stop it, because it holds port 4318, and copy its settings and traces here once.
# The old containers, volumes and files are left in place.
migrate_old_lens() {
  local old_env="$ROOT/litellm/lens/.env" marker="$LENS_DIR/.migrating" image
  if [ -n "$(docker ps -q --filter label=com.docker.compose.project=lens)" ]; then
    echo "Stopping the old separate Lens stack; Lens runs inside AI Control now."
    docker compose -p lens stop || return 1
  fi
  if [ ! -f "$marker" ]; then
    [ ! -f "$LENS_DIR/.env" ] && [ -f "$old_env" ] || return 0
    docker volume inspect lens_clickhouse_data >/dev/null 2>&1 || return 0
    if docker volume inspect ai-control_clickhouse_data >/dev/null 2>&1; then
      echo "[WARN] ai-control_clickhouse_data exists but $LENS_DIR/.env does not; not overwriting that data."
      return 1
    fi
    : > "$marker" || return 1
  fi
  echo "Copying traces from the old Lens stack..."
  ( umask 077; cp "$old_env" "$LENS_DIR/.env" ) || return 1
  lens_compose create clickhouse >/dev/null || return 1
  image="$(docker inspect --format '{{.Config.Image}}' "$(lens_compose ps -aq clickhouse)")" || return 1
  # The marker makes an interrupted copy start over instead of running on half the data.
  docker run --rm --network none --user 0:0 --entrypoint sh \
    -v lens_clickhouse_data:/from:ro -v ai-control_clickhouse_data:/to "$image" \
    -c 'find /to -mindepth 1 -delete && cp -a /from/. /to/' || return 1
  rm -f "$marker"
}

# Prepare LiteLLM Lens in AI_CONTROL_DIR/lens: compose file, credentials, and the
# settings that connect Lens and the gateway to each other. Follows
#   https://docs.litellm.ai/docs/proxy/lens/deployment/local
#   https://docs.litellm.ai/docs/proxy/lens/deployment/litellm
# Existing secrets and traces are kept. Returns 1 if Lens cannot be prepared.
setup_lens() {
  local version major minor key public_url
  version="$(docker compose version --short 2>/dev/null)"; version="${version#v}"
  major="${version%%.*}"; minor="${version#*.}"; minor="${minor%%.*}"
  if [ "$major" -lt 2 ] || { [ "$major" -eq 2 ] && [ "$minor" -lt 24 ]; }; then
    echo "[WARN] Lens needs Docker Compose 2.24 or newer (found $version)."
    return 1
  fi

  mkdir -p "$LENS_DIR" || return 1
  if [ ! -f "$LENS_DIR/compose.yaml" ]; then
    echo "Downloading the Lens compose file..."
    curl -fsSL "$LENS_COMPOSE_URL" -o "$LENS_DIR/compose.yaml.tmp" \
      && mv "$LENS_DIR/compose.yaml.tmp" "$LENS_DIR/compose.yaml" || return 1
  fi
  migrate_old_lens || return 1

  # Let Lens write its own .env (admin token, ClickHouse password) before adding
  # anything to it: Lens does not generate them when .env already exists.
  # The output contains the admin token, so keep it off the terminal.
  if [ ! -f "$LENS_DIR/.env" ]; then
    lens_compose run --rm --no-deps credentials >/dev/null || return 1
    [ -f "$LENS_DIR/.env" ] || return 1
  fi

  # Secrets shared by both sides, and the key Lens uses to call the gateway's models.
  for key in LITELLM_LENS_SERVICE_TOKEN LENS_GATEWAY_SECRET LENS_GATEWAY_API_KEY; do
    [ -n "$(env_value "$key" "$LENS_DIR/.env")" ] && continue
    local secret; secret="$(openssl rand -hex 32)" || return 1
    [ "$key" = LENS_GATEWAY_API_KEY ] && secret="sk-lens-$secret"
    set_env_value "$key" "$secret" "$LENS_DIR/.env" || return 1
  done
  # Lens reaches the gateway by service name; 127.0.0.1 would be Lens itself.
  set_env_value LENS_GATEWAY_API_BASE "http://litellm:${LITELLM_PORT}" "$LENS_DIR/.env" || return 1
  if [ -n "$(env_value LENS_GATEWAY_PUBLIC_URL "$LENS_DIR/.env")" ]; then
    set_env_value LENS_GATEWAY_PUBLIC_URL "http://127.0.0.1:${LITELLM_PORT}" "$LENS_DIR/.env" || return 1
  fi

  public_url="$(env_value LENS_PUBLIC_URL "$LENS_DIR/.env")"
  ( umask 077
    {
      printf 'LITELLM_LENS_URL=http://lens:4318\n'
      printf 'LITELLM_LENS_PUBLIC_URL=%s\n' "${public_url:-http://localhost:4318}"
      printf 'LITELLM_LENS_SERVICE_TOKEN=%s\n' "$(env_value LITELLM_LENS_SERVICE_TOKEN "$LENS_DIR/.env")"
      printf 'LENS_GATEWAY_SECRET=%s\n' "$(env_value LENS_GATEWAY_SECRET "$LENS_DIR/.env")"
    } > "$DIR/lens-gateway.env" ) || return 1
  chmod 600 "$LENS_DIR/.env" "$DIR/lens-gateway.env"
}

# Wait until the gateway on host port $1 is ready (up to 3 minutes).
wait_gateway() {
  echo "Waiting for the gateway..."
  for _ in $(seq 1 90); do
    curl -sf "http://127.0.0.1:$1/health/readiness" >/dev/null 2>&1 && return 0
    sleep 2
  done
  return 1
}

# Make sure an Admin UI account with its own password exists, so sign-in with the
# master key can be turned off without locking anyone out. An existing admin that
# has a password is left alone, also after its password was changed in the UI.
# LiteLLM only accepts passwords through an invitation, so create and claim one.
ensure_admin() {
  local count
  count="$("${COMPOSE[@]}" exec -T db psql -U litellm -d litellm -tAc \
    "select count(*) from \"LiteLLM_UserTable\" where user_role='proxy_admin' and password is not null and user_email is not null")" || return 1
  [ "$count" = 0 ] || return 0

  AI_CONTROL_ADMIN_EMAIL="${AI_CONTROL_ADMIN_EMAIL:-$(env_value AI_CONTROL_ADMIN_EMAIL .env)}"
  AI_CONTROL_ADMIN_EMAIL="${AI_CONTROL_ADMIN_EMAIL:-admin@ai-control.local}"
  AI_CONTROL_ADMIN_PASSWORD="${AI_CONTROL_ADMIN_PASSWORD:-$(env_value AI_CONTROL_ADMIN_PASSWORD .env)}"
  # The prefix covers LiteLLM's password policy (upper, lower, digit, special).
  [ -n "$AI_CONTROL_ADMIN_PASSWORD" ] || AI_CONTROL_ADMIN_PASSWORD="Ac1-$(openssl rand -hex 16)" || return 1
  set_env_value AI_CONTROL_ADMIN_EMAIL "$AI_CONTROL_ADMIN_EMAIL" .env || return 1
  set_env_value AI_CONTROL_ADMIN_PASSWORD "$AI_CONTROL_ADMIN_PASSWORD" .env || return 1
  export AI_CONTROL_ADMIN_EMAIL AI_CONTROL_ADMIN_PASSWORD

  echo "Creating the Admin UI account $AI_CONTROL_ADMIN_EMAIL..."
  # Runs in the gateway container: it already has the master key and PyJWT.
  "${COMPOSE[@]}" exec -T -e AI_CONTROL_ADMIN_EMAIL -e AI_CONTROL_ADMIN_PASSWORD \
    -e "GATEWAY=http://127.0.0.1:${LITELLM_PORT}" litellm python - <<'PY'
import json, os, sys, urllib.error, urllib.request
import jwt

env = os.environ
master, email, password = env["LITELLM_MASTER_KEY"], env["AI_CONTROL_ADMIN_EMAIL"], env["AI_CONTROL_ADMIN_PASSWORD"]
user_id = "ai-control-admin"


def call(path, body=None, token=master):
    request = urllib.request.Request(
        env["GATEWAY"] + path,
        data=None if body is None else json.dumps(body).encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


try:
    try:
        call("/user/new", {"user_id": user_id, "user_email": email, "user_role": "proxy_admin",
                           "auto_create_key": False, "send_invite_email": False})
    except urllib.error.HTTPError:
        call(f"/user/info?user_id={user_id}")  # fine if an earlier run already created it
    invite = call("/invitation/new", {"user_id": user_id})["id"]
    page_token = call(f"/onboarding/get_token?invite_link={invite}")["token"]
    onboarding = jwt.decode(page_token, options={"verify_signature": False})["key"]
    call("/onboarding/claim_token", {"invitation_link": invite, "user_id": user_id, "password": password}, onboarding)
    call("/v2/login", {"username": email, "password": password})
except urllib.error.HTTPError as error:
    sys.exit(f"{error.url.split('?')[0]}: HTTP {error.code} {error.read().decode()[:300]}")
PY
}

# Register LENS_GATEWAY_API_KEY as a gateway virtual key, limited to the model
# routes Lens needs (skipped if the key already works), then have Lens reconnect:
# Lens starts before the gateway is ready, so its own first attempt can fail.
# Keys go to curl on stdin, so they do not show up in the process list.
connect_lens_models() {
  local base="http://127.0.0.1:$1" key master admin lens_url
  key="$(env_value LENS_GATEWAY_API_KEY "$LENS_DIR/.env")"
  master="$(env_value LITELLM_MASTER_KEY "$DIR/.env")"
  if ! printf 'header = "Authorization: Bearer %s"\n' "$key" \
    | curl -sf -K - "$base/model_group/info" >/dev/null 2>&1; then
    curl -sf -o /dev/null -K - "$base/key/generate" <<EOF || return 1
header = "Authorization: Bearer $master"
header = "Content-Type: application/json"
data = "{\"key\":\"$key\",\"key_alias\":\"ai-control-lens-${key: -8}\",\"models\":[\"all-proxy-models\"],\"allowed_routes\":[\"/model_group/info\",\"/chat/completions\",\"/v1/chat/completions\",\"/embeddings\",\"/v1/embeddings\",\"/decisions\",\"/v1/decisions\"]}"
EOF
  fi
  admin="$(env_value LENS_ADMIN_TOKEN "$LENS_DIR/.env")"
  lens_url="http://127.0.0.1:$(env_value LENS_PORT "$LENS_DIR/.env")"
  [ "$lens_url" != "http://127.0.0.1:" ] || lens_url="http://127.0.0.1:4318"
  for _ in $(seq 1 30); do
    printf 'header = "Authorization: Bearer %s"\n' "$admin" \
      | curl -sf -X POST -K - "$lens_url/lens/admin/gateway/refresh" 2>/dev/null \
      | grep -q '"connected":true' && return 0
    sleep 2
  done
  return 1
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

# config.yaml is rewritten below; remember whether env-credential login was already off.
ENV_LOGIN_OFF=0
if grep -q '^  disable_env_credential_login: true' "$DIR/config.yaml" 2>/dev/null; then ENV_LOGIN_OFF=1; fi

# Turn off Admin UI sign-in with the master key (UI_USERNAME/UI_PASSWORD).
disable_env_login() {
  printf '\ngeneral_settings:\n  disable_env_credential_login: true\n' >> "$DIR/config.yaml"
}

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

  # Thai cyber-security model, callable directly by name (not through the router)
  - model_name: cyber-th
    litellm_params:
      model: ollama_chat/${CYBER_MODEL}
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
if [ "$ENV_LOGIN_OFF" = "1" ]; then disable_env_login; fi

# Compose override: pin the image, mount config.yaml, let the gateway reach
# Ollama on the host. The quickstart stack already supplies Postgres, the
# Admin UI, DATABASE_URL and STORE_MODEL_IN_DB.
cat > "$DIR/docker-compose.ai-control.yml" <<EOF
# Compose override for the AI Control stack (LiteLLM quickstart + Postgres + UI).
services:
  litellm:
    image: ${LITELLM_IMAGE}
    # Listen on LITELLM_PORT inside the container too, so Lens and other
    # containers in this project reach this gateway at http://litellm:${LITELLM_PORT} (Lens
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

# LiteLLM Lens (tracing UI): part of this Compose project, so it shares the default
# network with the gateway. "include" keeps its paths and .env inside lens/.
LENS_ON=0
if [ "$LENS" = "1" ]; then
  if ! setup_lens; then
    echo "[WARN] Lens could not be prepared; starting AI Control without it."
  else
    LENS_ON=1
    cat >> "$DIR/docker-compose.ai-control.yml" <<EOF
    env_file:
      - lens-gateway.env

include:
  - path: lens/compose.yaml
    project_directory: lens
    env_file: lens/.env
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
# --remove-orphans drops Lens containers after switching to LENS=0; volumes stay.
"${COMPOSE[@]}" up -d --remove-orphans
PORT="$(sed -n 's/^LITELLM_PORT=//p' .env | tail -1)"
wait_gateway "${PORT:-4100}" || { echo "[ERROR] The gateway did not become ready. Check: bash scripts/setup-ai-control.sh logs" >&2; exit 1; }
if ! ensure_admin; then
  echo "[WARN] The Admin UI account could not be created. Fix the error above and re-run this script."
elif [ "$ENV_LOGIN_OFF" = "0" ]; then
  disable_env_login
  ENV_LOGIN_OFF=1
  "${COMPOSE[@]}" restart litellm
  wait_gateway "${PORT:-4100}" || { echo "[ERROR] The gateway did not come back. Check: bash scripts/setup-ai-control.sh logs" >&2; exit 1; }
fi
if [ "$LENS_ON" = "1" ]; then
  connect_lens_models "${PORT:-4100}" \
    || echo "[WARN] Lens is running, but its model connection was not set up. Re-run this script, or check: bash scripts/setup-ai-control.sh logs"
fi
echo
echo "AI Control is running (LiteLLM + Postgres + Admin UI, in Docker)."
echo "  Admin UI : http://127.0.0.1:${PORT:-4100}/ui"
if [ "$ENV_LOGIN_OFF" = "1" ]; then
  echo "             sign in with AI_CONTROL_ADMIN_EMAIL and AI_CONTROL_ADMIN_PASSWORD from $DIR/.env"
  echo "             (or your own admin account; the master key no longer signs in here, only to the API)"
else
  echo "             username: admin, password: LITELLM_MASTER_KEY in $DIR/.env"
fi
echo "  API      : http://127.0.0.1:${PORT:-4100}/v1"
echo "  Endpoint : set your agent's model to  auto-agent"
echo "  Router   : ${FAST_MODEL}  (fast)  ->  ${DEEP_MODEL}  (deep)"
echo "  Direct   : fable-coder (${FABLE_MODEL}),  cyber-th (${CYBER_MODEL})"
echo "  Ollama   : reached at ${OLLAMA_API_BASE}; keep Ollama running on the host"
if [ "$LENS_ON" = "1" ]; then
  LENS_UI="$(env_value LITELLM_LENS_PUBLIC_URL lens-gateway.env)"
  echo "  Lens     : ${LENS_UI%/}/ui/  (Admin token: LENS_ADMIN_TOKEN in $LENS_DIR/.env)"
  echo "             or select Lens in the Admin UI sidebar"
  echo "             Lens calls the gateway at http://litellm:${LITELLM_PORT}"
fi
echo "  Logs     : bash scripts/setup-ai-control.sh logs"
echo
echo "Point an agent at AI Control:"
echo "  export OPENAI_BASE_URL=http://127.0.0.1:${PORT:-4100}/v1"
echo "  export OPENAI_API_KEY=\$(sed -n 's/^LITELLM_MASTER_KEY=//p' $DIR/.env)"
echo "  # then set the model to: auto-agent"
