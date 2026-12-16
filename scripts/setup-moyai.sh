#!/usr/bin/env bash
# Run Moyai (BerriAI's self-hosted coding agent) on this machine, against the
# LiteLLM gateway from scripts/setup-litellm.sh and the model server from
# scripts/start.sh.
#   bash scripts/setup-moyai.sh [up|status|logs|down|restart|build]   (default: up)
#
# Env: MOYAI_DIR       checkout location         (default <parent of this repo>/moyai)
#      MOYAI_PORT      control plane + UI port   (default 8787)
#      MOYAI_RUNNER_PORT  agent runner port      (default 8788)
#      MOYAI_DB_PORT   Postgres host port        (default 5433)
#      LITELLM_API_URL gateway                   (default http://127.0.0.1:4000)
#      MOYAI_MODEL     model name in the gateway (default qwen4-fable-llamacpp)
#      MOYAI_PULL=1    git pull the checkout before starting
#
# What "up" does: clone and build BerriAI/moyai, install the Claude Code ACP
# adapter, start Postgres in Docker (configs/moyai.compose.yml), then start the
# runner (runs agents in a workspace) and the control plane.
# Runtime files (env, logs, pids, workspaces) live in .moyai/ next to this repo.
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
case "$ACTION" in up|status|logs|down|restart|build) ;; *) echo "Usage: bash scripts/setup-moyai.sh [up|status|logs|down|restart|build]" >&2; exit 1 ;; esac

MOYAI_DIR="${MOYAI_DIR:-$(cd "$ROOT/.." && pwd)/moyai}"
MOYAI_PORT="${MOYAI_PORT:-8787}"
RUNNER_PORT="${MOYAI_RUNNER_PORT:-8788}"
DB_PORT="${MOYAI_DB_PORT:-5433}"
GATEWAY="${LITELLM_API_URL:-http://127.0.0.1:4000}"
MODEL="${MOYAI_MODEL:-qwen4-fable-llamacpp}"
REPO_URL="https://github.com/BerriAI/moyai.git"
HARNESS_PKG="@agentclientprotocol/claude-agent-acp@0.118.0"
RUN="$ROOT/.moyai"
ENV_FILE="$RUN/env"
COMPOSE=(docker compose -p moyai -f "$ROOT/configs/moyai.compose.yml")

say()  { printf '%s\n' "$*"; }
fail() { printf '%s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

wait_http() { # wait_http URL TIMEOUT_SECONDS
  local url="$1" limit="${2:-90}" i=0
  while [ "$i" -lt "$limit" ]; do
    curl -fsS -m 2 "$url" >/dev/null 2>&1 && return 0
    sleep 1
    i=$((i + 1))
  done
  return 1
}

http_ok() { curl -fsS -m 3 "$1" >/dev/null 2>&1; }

pid_of() { cat "$RUN/$1.pid" 2>/dev/null || true; }
alive()  { local pid="$1"; [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; }

stop_name() { # stop_name server|runner PORT
  local name="$1" port="$2" pid pids="" p listener
  pid="$(pid_of "$name")"
  alive "$pid" && pids="$pid"
  if have lsof; then
    while read -r listener; do
      [ -n "$listener" ] || continue
      [ "$listener" = "$$" ] && continue
      case " $pids " in *" $listener "*) ;; *) pids="$pids $listener" ;; esac
    done < <(lsof -tiTCP:"$port" -sTCP:LISTEN 2>/dev/null || true)
  fi
  rm -f "$RUN/$name.pid"
  pids="$(echo "$pids" | xargs 2>/dev/null || true)"
  [ -n "$pids" ] || return 0
  say "Stopping $name ($pids)..."
  kill $pids 2>/dev/null || true
  for _ in $(seq 1 10); do
    local left=""
    for p in $pids; do alive "$p" && left="$left $p"; done
    [ -z "$left" ] && return 0
    sleep 1
  done
  kill -9 $pids 2>/dev/null || true
}

load_key() {
  if [ -n "${LITELLM_API_KEY:-}" ]; then return 0; fi
  local f="$ROOT/litellm/.env"
  [ -f "$f" ] || return 0
  LITELLM_API_KEY="$(sed -n 's/^LITELLM_MASTER_KEY=//p' "$f" | tail -1)"
  export LITELLM_API_KEY
}

write_env() {
  local secret="$1" tmp="$ENV_FILE.tmp"
  umask 077
  {
    echo "# Written by scripts/setup-moyai.sh. Local single-process Moyai; edit the"
    echo "# script's env block instead of this file so changes survive an upgrade."
    echo "MOYAI_AUTH_MODE=dev"
    echo "MOYAI_PUBLIC_URL=http://127.0.0.1:$MOYAI_PORT"
    echo "PORT=$MOYAI_PORT"
    echo "HOST=127.0.0.1"
    echo "MOYAI_SESSION_SECRET=$secret"
    echo "DATABASE_URL=postgresql://moyai:moyai@127.0.0.1:$DB_PORT/moyai"
    echo "MOYAI_TEMPORAL_ENABLED=false"
    echo "MOYAI_SANDBOX_ENDPOINTS=http://127.0.0.1:$RUNNER_PORT"
    echo "MOYAI_LOCAL_CHECKPOINT_DIR=$RUN/checkpoints"
    echo "LITELLM_API_BASE=$GATEWAY/v1"
    echo "LITELLM_API_KEY=${LITELLM_API_KEY:-none}"
    echo "MOYAI_DEFAULT_MODEL=$MODEL"
  } > "$tmp"
  mv "$tmp" "$ENV_FILE"
}

require_stack() {
  have node || fail "node not found. Install Node 22 or newer."
  local major
  major="$(node -p 'process.versions.node.split(".")[0]')"
  [ "$major" -ge 22 ] || fail "Moyai needs Node 22+; found $(node -v)."
  have npm || fail "npm not found."
  have git || fail "git not found."
  have curl || fail "curl not found."
  have docker || fail "docker not found. Install Docker Desktop."
  docker info >/dev/null 2>&1 || {
    say "Docker is not running, starting it with scripts/docker.sh..."
    bash "$ROOT/scripts/docker.sh" start
  }
}

checkout() {
  if [ ! -d "$MOYAI_DIR" ]; then
    say "Cloning BerriAI/moyai into $MOYAI_DIR..."
    git clone --depth 1 "$REPO_URL" "$MOYAI_DIR" || fail "git clone failed."
    return 0
  fi
  [ -f "$MOYAI_DIR/package.json" ] || fail "$MOYAI_DIR exists but is not a Moyai checkout. Move it away or set MOYAI_DIR."
  if [ "${MOYAI_PULL:-0}" = "1" ] && [ -d "$MOYAI_DIR/.git" ]; then
    say "Pulling $MOYAI_DIR..."
    git -C "$MOYAI_DIR" pull --ff-only
  fi
}

deps() {
  if [ ! -d "$MOYAI_DIR/node_modules" ]; then
    say "Installing dependencies (npm ci)..."
    ( cd "$MOYAI_DIR" && npm ci --no-audit --no-fund --fetch-retries=5 --fetch-timeout=300000 )
  fi
  if [ ! -f "$MOYAI_DIR/packages/server/dist/index.js" ] || [ ! -f "$MOYAI_DIR/packages/web/dist/index.html" ]; then
    say "Building Moyai (server, runner, web UI)..."
    ( cd "$MOYAI_DIR" && npm run build )
  fi
  if ! have claude-code-acp; then
    say "Installing the Claude Code ACP adapter ($HARNESS_PKG)..."
    npm install -g --no-audit --no-fund "$HARNESS_PKG" || say "Adapter install failed. Moyai starts, but Claude Code sessions need claude-code-acp on PATH."
    # The package ships claude-agent-acp; Moyai's harness catalog calls claude-code-acp.
    local adapter bin_dir
    adapter="$(command -v claude-agent-acp || true)"
    if [ -n "$adapter" ]; then
      bin_dir="$(dirname "$adapter")"
      ln -sf "$adapter" "$bin_dir/claude-code-acp" 2>/dev/null \
        || ln -sf "$adapter" "$HOME/.local/bin/claude-code-acp" 2>/dev/null || true
      hash -r 2>/dev/null || true
    fi
  fi
}

database() {
  say "Starting Postgres on 127.0.0.1:$DB_PORT..."
  MOYAI_DB_PORT="$DB_PORT" "${COMPOSE[@]}" up -d db >/dev/null
  local i=0
  until "${COMPOSE[@]}" exec -T db pg_isready -U moyai -d moyai >/dev/null 2>&1; do
    i=$((i + 1))
    [ "$i" -gt 60 ] && fail "Postgres did not become ready. Logs: docker compose -p moyai logs db"
    sleep 1
  done
}

start_runner() {
  : > "$RUN/runner.log" 2>/dev/null || true
  (
    set -a; . "$ENV_FILE"; set +a
    cd "$MOYAI_DIR"
    exec env PORT="$RUNNER_PORT" HOST=127.0.0.1 \
      MOYAI_PUBLIC_URL="http://127.0.0.1:$MOYAI_PORT" \
      MOYAI_WORKSPACE_DIR="$RUN/workspace" \
      node packages/runner/dist/index.js
  ) >> "$RUN/runner.log" 2>&1 &
  echo $! > "$RUN/runner.pid"
  wait_http "http://127.0.0.1:$RUNNER_PORT/health" 60 || {
    tail -n 20 "$RUN/runner.log" >&2
    fail "Runner did not start. See .moyai/runner.log"
  }
}

start_server() {
  : > "$RUN/server.log" 2>/dev/null || true
  (
    set -a; . "$ENV_FILE"; set +a
    cd "$MOYAI_DIR"
    exec node packages/server/dist/index.js
  ) >> "$RUN/server.log" 2>&1 &
  echo $! > "$RUN/server.pid"
  wait_http "http://127.0.0.1:$MOYAI_PORT/api/health" 90 || {
    tail -n 30 "$RUN/server.log" >&2
    fail "Moyai did not start. See .moyai/server.log"
  }
}

up() {
  require_stack
  checkout
  deps
  load_key
  mkdir -p "$RUN/workspace" "$RUN/checkpoints"
  # Keep the session secret across restarts so sign-ins survive an upgrade.
  secret="$(sed -n 's/^MOYAI_SESSION_SECRET=//p' "$ENV_FILE" 2>/dev/null | tail -1 || true)"
  if [ -z "$secret" ]; then
    have openssl || fail "openssl not found (needed to generate MOYAI_SESSION_SECRET)."
    secret="$(openssl rand -hex 32)"
  fi
  write_env "$secret"
  database

  if http_ok "$GATEWAY/health/liveliness"; then
    say "LiteLLM gateway is up at $GATEWAY."
  else
    say "WARNING: no LiteLLM gateway at $GATEWAY. Start it with: bash scripts/setup-litellm.sh"
    say "         Moyai will still start; model calls fail until the gateway answers."
  fi
  if ! http_ok "http://127.0.0.1:8091/health"; then
    say "Note: no llama.cpp server on :8091 yet. Start one with: bash scripts/start.sh Q4_K_M q8"
  fi

  stop_name runner "$RUNNER_PORT"
  stop_name server "$MOYAI_PORT"
  start_runner
  start_server

  say ""
  say "Moyai is running."
  say "  UI        : http://127.0.0.1:$MOYAI_PORT"
  say "  Model     : $MODEL via $GATEWAY/v1"
  say "  Runtime   : single process, no Temporal, runner at http://127.0.0.1:$RUNNER_PORT"
  say "  Workspace : $RUN/workspace   (agents write here)"
  say "  Env file  : $ENV_FILE   (dev auth: no sign-in)"
  say "  Logs      : bash scripts/setup-moyai.sh logs"
  say "  Stop      : bash scripts/setup-moyai.sh down"
}

status() {
  if http_ok "http://127.0.0.1:$MOYAI_PORT/api/health"; then say "Moyai     : running on http://127.0.0.1:$MOYAI_PORT"
  else say "Moyai     : not running"; fi
  if http_ok "http://127.0.0.1:$RUNNER_PORT/health"; then say "Runner    : running on http://127.0.0.1:$RUNNER_PORT"
  else say "Runner    : not running"; fi
  if http_ok "$GATEWAY/health/liveliness"; then say "Gateway   : running at $GATEWAY"
  else say "Gateway   : not reachable at $GATEWAY"; fi
  if http_ok "http://127.0.0.1:8091/health"; then say "llama.cpp : running on :8091"
  else say "llama.cpp : not running on :8091"; fi
  if have claude-code-acp; then say "Harness   : claude-code-acp $(command -v claude-code-acp)"
  else say "Harness   : claude-code-acp missing (Claude Code sessions will fail)"; fi
  if docker info >/dev/null 2>&1; then
    local pg_state
    pg_state="$(MOYAI_DB_PORT="$DB_PORT" "${COMPOSE[@]}" ps --format '{{.State}}' db 2>/dev/null | tail -1 || true)"
    say "Postgres  : ${pg_state:-not running}"
  else
    say "Postgres  : Docker is not running"
  fi
}

case "$ACTION" in
  up)      up ;;
  build)   require_stack; checkout; deps ;;
  status)  status ;;
  logs)
    [ -f "$RUN/server.log" ] || fail "Nothing to show yet. Run: bash scripts/setup-moyai.sh"
    tail -n 40 -f "$RUN/server.log" "$RUN/runner.log"
    ;;
  down)
    stop_name server "$MOYAI_PORT"
    stop_name runner "$RUNNER_PORT"
    if docker info >/dev/null 2>&1; then
      "${COMPOSE[@]}" down >/dev/null 2>&1 || true
      say "Postgres stopped (data kept in the moyai_moyai-db volume)."
    fi
    say "Moyai stopped."
    ;;
  restart)
    stop_name server "$MOYAI_PORT"
    stop_name runner "$RUNNER_PORT"
    up
    ;;
esac
