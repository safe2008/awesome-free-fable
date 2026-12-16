#!/usr/bin/env bash
# Start or stop Docker Desktop, the daemon the LiteLLM stack needs
# (bash scripts/setup-litellm.sh).
#   bash scripts/docker.sh [start|stop|status|restart]   (default: start)
# Env: WAIT (seconds to wait for the daemon to come up or go down, default 120)
set -euo pipefail

ACTION="${1:-start}"
case "$ACTION" in
  start|stop|status|restart) ;;
  *) echo "Usage: bash scripts/docker.sh [start|stop|status|restart]" >&2; exit 1 ;;
esac
WAIT="${WAIT:-120}"
OS="$(uname -s)"

daemon_up() { docker info >/dev/null 2>&1; }

# Docker Desktop 4.37+ ships a CLI (`docker desktop ...`); older versions do not.
desktop_cli() { command -v docker >/dev/null 2>&1 && docker desktop version >/dev/null 2>&1; }

# Is the Docker Desktop app itself running? (daemon_up can be false while it starts)
desktop_running() {
  case "$OS" in
    Darwin) pgrep -f 'Docker.app/Contents/MacOS' >/dev/null 2>&1 ;;
    *)      pgrep -f 'Docker Desktop' >/dev/null 2>&1 ;;
  esac
}

wait_for() {  # wait_for up|down
  local want="$1" i=0
  while [ "$i" -lt "$WAIT" ]; do
    if [ "$want" = up ] && daemon_up; then return 0; fi
    if [ "$want" = down ] && ! daemon_up && ! desktop_running; then return 0; fi
    sleep 1
    i=$((i + 1))
  done
  return 1
}

start() {
  if daemon_up; then
    echo "Docker is already running."
    return 0
  fi
  command -v docker >/dev/null 2>&1 || {
    echo "docker not found. Install Docker Desktop: https://www.docker.com/products/docker-desktop/" >&2
    exit 1
  }
  echo "Starting Docker Desktop (this can take a minute)..."
  if desktop_cli && docker desktop start >/dev/null 2>&1; then
    :
  elif [ "$OS" = Darwin ]; then
    open -a Docker || { echo "Could not open Docker.app. Is it installed in /Applications?" >&2; exit 1; }
  elif command -v systemctl >/dev/null 2>&1; then
    systemctl --user start docker-desktop 2>/dev/null || sudo systemctl start docker
  else
    echo "Don't know how to start Docker on $OS. Start Docker Desktop by hand." >&2
    exit 1
  fi
  if wait_for up; then
    echo "Docker is up: $(docker info --format '{{.ServerVersion}}' 2>/dev/null || echo running)"
  else
    echo "Docker did not answer within ${WAIT}s. Open the Docker Desktop window and check for errors." >&2
    exit 1
  fi
}

stop() {
  if ! daemon_up && ! desktop_running; then
    echo "Docker is not running."
    return 0
  fi
  if daemon_up; then
    local running
    running="$(docker ps --format '{{.Names}}' 2>/dev/null | tr '\n' ' ' || true)"
    [ -n "${running// /}" ] && echo "Containers that will stop: $running"
  fi
  echo "Stopping Docker Desktop..."
  if desktop_cli; then
    docker desktop stop >/dev/null 2>&1 || true
  fi
  if [ "$OS" = Darwin ] && desktop_running; then
    osascript -e 'quit app "Docker"' >/dev/null 2>&1 || true
  fi
  if wait_for down; then
    echo "Docker stopped."
  else
    echo "Docker is still running after ${WAIT}s. Quit it from its menu bar icon." >&2
    exit 1
  fi
}

status() {
  if daemon_up; then
    echo "Docker is running."
    echo "  Server   : $(docker info --format '{{.ServerVersion}}' 2>/dev/null || echo unknown)"
    echo "  Containers running: $(docker ps -q 2>/dev/null | wc -l | tr -d ' ')"
    return 0
  fi
  echo "Docker is not running."
  desktop_running && echo "  (Docker Desktop is open, but its engine is not running yet.)"
  return 1
}

case "$ACTION" in
  start)   start ;;
  stop)    stop ;;
  status)  status ;;
  restart) stop; start ;;
esac
