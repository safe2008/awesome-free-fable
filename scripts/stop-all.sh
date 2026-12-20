#!/usr/bin/env bash
# Stop the whole local stack: both model servers, the LiteLLM gateway and Docker,
# then eject the models drive.
#   bash scripts/stop-all.sh
# Keeps going even if a part is already down.
# Env: KEEP_DOCKER=1 to leave Docker Desktop running.
#      KEEP_DRIVE=1  to leave the models drive mounted.
#      DRIVE         the volume to eject (default: the mount under /Volumes that
#                    holds MODELS_DIR, else /Volumes/LLM_DRIVE).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/.env" ]; then
  while IFS='=' read -r key value; do
    key="${key%$'\r'}"; value="${value%$'\r'}"
    case "$key" in ''|'#'*) continue ;; esac
    [ -n "${!key-}" ] || export "$key=$value"
  done < "$ROOT/.env"
fi

# The volume to eject: /Volumes/<name> taken from MODELS_DIR when it lives there.
if [ -z "${DRIVE:-}" ]; then
  case "${MODELS_DIR:-}" in
    /Volumes/*) DRIVE="/Volumes/$(printf '%s' "${MODELS_DIR#/Volumes/}" | cut -d/ -f1)" ;;
    *)          DRIVE="/Volumes/LLM_DRIVE" ;;
  esac
fi

echo "==> 1/4 model servers (llama.cpp + vLLM on :8091 :8092 :8093 :8094)"
PORTS="${PORTS:-8091 8092 8093 8094}" bash "$ROOT/scripts/stop.sh" || true

echo "==> 2/4 LiteLLM gateway"
if docker info >/dev/null 2>&1; then
  if [ -f "$ROOT/litellm/.env" ]; then
    bash "$ROOT/scripts/setup-litellm.sh" down || true
  else
    echo "LiteLLM is not set up; nothing to stop."
  fi
else
  echo "Docker daemon is not running; the gateway is already down."
fi

echo "==> 3/4 Docker Desktop"
if [ "${KEEP_DOCKER:-}" = 1 ]; then
  echo "KEEP_DOCKER=1; leaving Docker Desktop running."
else
  bash "$ROOT/scripts/docker.sh" stop || true
fi

echo "==> 4/4 eject models drive ($DRIVE)"
if [ "${KEEP_DRIVE:-}" = 1 ]; then
  echo "KEEP_DRIVE=1; leaving $DRIVE mounted."
elif ! mount | grep -q " on $DRIVE "; then
  echo "$DRIVE is not mounted; nothing to eject."
else
  # Servers are stopped above, so the GGUF files are no longer open. If a Finder
  # window or shell still sits on the drive, diskutil reports what is using it.
  if diskutil eject "$DRIVE"; then
    echo "Ejected $DRIVE."
  else
    echo "Could not eject $DRIVE (something is still using it). It is left mounted." >&2
  fi
fi

echo "Done."
