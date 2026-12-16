#!/usr/bin/env bash
# Deploy Moyai to the kind cluster (configs/moyai-values-kind.yaml) and point it
# at the LiteLLM gateway running on this Mac.
#   bash scripts/deploy-moyai-kind.sh [up|status|down]   (default: up)
#
# Env: MOYAI_DIR        checkout               (default <parent of this repo>/moyai)
#      KIND_CLUSTER     kind cluster name      (default xdock)
#      KUBE_CONTEXT     kubectl context        (default kind-$KIND_CLUSTER)
#      MOYAI_NAMESPACE  namespace              (default moyai)
#      MOYAI_RELEASE    helm release name      (default moyai)
#      MOYAI_IMAGE      local image tag        (default moyai:kind)
#      MOYAI_SKIP_BUILD=1   reuse the image instead of building it
#
# What "up" does: builds the image, loads it into the kind node, applies
# Postgres + a static runner (configs/moyai-kind/), publishes the Mac's Docker
# host gateway as Service host-gateway so Pods can reach LiteLLM on :4000, then
# helm-installs charts/moyai.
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
case "$ACTION" in up|status|down) ;; *) echo "Usage: bash scripts/deploy-moyai-kind.sh [up|status|down]" >&2; exit 1 ;; esac

MOYAI_DIR="${MOYAI_DIR:-$(cd "$ROOT/.." && pwd)/moyai}"
KIND_CLUSTER="${KIND_CLUSTER:-xdock}"
CONTEXT="${KUBE_CONTEXT:-kind-$KIND_CLUSTER}"
NS="${MOYAI_NAMESPACE:-moyai}"
RELEASE="${MOYAI_RELEASE:-moyai}"
IMAGE="${MOYAI_IMAGE:-moyai:kind}"
GATEWAY_PORT="${LITELLM_PORT:-4000}"
GATEWAY="${LITELLM_API_URL:-http://127.0.0.1:$GATEWAY_PORT}"
NODE="$KIND_CLUSTER-control-plane"
K=("kubectl" --context "$CONTEXT")

say()  { printf '%s\n' "$*"; }
fail() { printf '%s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

probe_gateway() { # probe_gateway IP -> HTTP code, empty when unreachable
  docker exec "$NODE" curl -sS -m 3 -o /dev/null -w '%{http_code}' \
    "http://$1:$GATEWAY_PORT/health/liveliness" 2>/dev/null || true
}

# Docker Desktop forwards the Mac's loopback ports to containers through its own
# gateway address, so a kind Pod can reach a gateway published on 127.0.0.1:4000.
# Try the well-known address, then the kind network's default gateway.
host_gateway_ip() {
  local node_gw candidate
  node_gw="$(docker exec "$NODE" sh -c 'ip route | awk "/^default/ {print \$3; exit}"' 2>/dev/null || true)"
  for candidate in 192.168.65.254 "$node_gw"; do
    [ -n "$candidate" ] || continue
    if [ "$(probe_gateway "$candidate")" = "200" ]; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  return 1
}

master_key() {
  if [ -n "${LITELLM_API_KEY:-}" ]; then printf '%s' "$LITELLM_API_KEY"; return 0; fi
  local f="$ROOT/litellm/.env"
  [ -f "$f" ] || return 0
  sed -n 's/^LITELLM_MASTER_KEY=//p' "$f" | tail -1
}

require_tools() {
  for tool in docker kind kubectl helm curl; do have "$tool" || fail "$tool not found."; done
  docker info >/dev/null 2>&1 || { say "Docker is not running, starting it..."; bash "$ROOT/scripts/docker.sh" start; }
  kind get clusters 2>/dev/null | grep -qx "$KIND_CLUSTER" \
    || fail "kind cluster '$KIND_CLUSTER' not found. Create it, or set KIND_CLUSTER."
  [ -f "$MOYAI_DIR/package.json" ] || fail "$MOYAI_DIR is not a Moyai checkout. Run: bash scripts/setup-moyai.sh build"
  [ -f "$MOYAI_DIR/packages/web/dist/index.html" ] && [ -f "$MOYAI_DIR/packages/server/dist/index.js" ] \
    || fail "Moyai is not built yet. Run: bash scripts/setup-moyai.sh build"
}

find_gateway() {
  GATEWAY_IP="$(host_gateway_ip)" && { say "Pods can reach LiteLLM at $GATEWAY_IP:$GATEWAY_PORT."; return 0; }
  if ! curl -fsS -m 3 "$GATEWAY/health/liveliness" >/dev/null 2>&1; then
    fail "LiteLLM is not answering at $GATEWAY. Start it with: bash scripts/setup-litellm.sh"
  fi
  say "LiteLLM answers on this Mac but not from the kind cluster." >&2
  say "Last resort: expose the proxy on all interfaces, then restart it:" >&2
  say "  sed -i.bak 's/^LITELLM_BIND=.*/LITELLM_BIND=0.0.0.0:/' litellm/.env" >&2
  say "  bash scripts/setup-litellm.sh restart" >&2
  say "That also makes the proxy reachable from other machines on your network." >&2
  exit 1
}

apply_gateway_bridge() {
  "${K[@]}" apply -f - <<EOF
apiVersion: v1
kind: Service
metadata:
  name: host-gateway
  namespace: $NS
spec:
  ports:
    - port: $GATEWAY_PORT
      targetPort: $GATEWAY_PORT
      protocol: TCP
---
apiVersion: discovery.k8s.io/v1
kind: EndpointSlice
metadata:
  name: host-gateway
  namespace: $NS
  labels:
    kubernetes.io/service-name: host-gateway
addressType: IPv4
ports:
  - port: $GATEWAY_PORT
    protocol: TCP
endpoints:
  - addresses: ["$GATEWAY_IP"]
EOF
  local key
  key="$(master_key)"
  [ -n "$key" ] || key=none
  "${K[@]}" -n "$NS" create secret generic moyai-gateway \
    --from-literal=LITELLM_API_KEY="$key" --dry-run=client -o yaml \
    | "${K[@]}" apply -f - >/dev/null
}

build_image() {
  if [ "${MOYAI_SKIP_BUILD:-0}" = "1" ]; then
    say "Skipping the image build (MOYAI_SKIP_BUILD=1)."
    return 0
  fi
  say "Building $IMAGE from $MOYAI_DIR (first build takes a few minutes)..."
  docker build -t "$IMAGE" "$MOYAI_DIR"
}

up() {
  require_tools
  find_gateway
  build_image
  say "Loading $IMAGE into kind cluster $KIND_CLUSTER..."
  kind load docker-image "$IMAGE" --name "$KIND_CLUSTER"

  "${K[@]}" create namespace "$NS" --dry-run=client -o yaml | "${K[@]}" apply -f - >/dev/null
  apply_gateway_bridge
  "${K[@]}" apply -f "$ROOT/configs/moyai-kind/postgres.yaml" -f "$ROOT/configs/moyai-kind/runner.yaml"

  say "Installing the Helm release..."
  helm --kube-context "$CONTEXT" upgrade --install "$RELEASE" "$MOYAI_DIR/charts/moyai" \
    --namespace "$NS" -f "$ROOT/configs/moyai-values-kind.yaml" --wait --timeout 10m

  say ""
  say "Moyai is deployed to kind cluster $KIND_CLUSTER (namespace $NS)."
  say "  UI    : kubectl -n $NS port-forward svc/$RELEASE 8787:8787   then open http://127.0.0.1:8787"
  say "  Status: bash scripts/deploy-moyai-kind.sh status"
  say "  Remove: bash scripts/deploy-moyai-kind.sh down"
  say ""
  say "The model still comes from this Mac, so keep llama.cpp"
  say "(bash scripts/start.sh Q4_K_M q8) and LiteLLM (bash scripts/setup-litellm.sh) running."
}

status() {
  local out
  out="$(helm --kube-context "$CONTEXT" -n "$NS" status "$RELEASE" 2>/dev/null | sed -n '1,3p' || true)"
  if [ -n "$out" ]; then say "$out"; else say "Release $RELEASE not found in $NS."; fi
  say ""
  "${K[@]}" -n "$NS" get pods 2>/dev/null || true
  say ""
  "${K[@]}" -n "$NS" get svc 2>/dev/null || true
}

down() {
  helm --kube-context "$CONTEXT" -n "$NS" uninstall "$RELEASE" 2>/dev/null || true
  "${K[@]}" -n "$NS" delete -f "$ROOT/configs/moyai-kind/postgres.yaml" -f "$ROOT/configs/moyai-kind/runner.yaml" --ignore-not-found 2>/dev/null || true
  "${K[@]}" -n "$NS" delete service host-gateway --ignore-not-found 2>/dev/null || true
  "${K[@]}" -n "$NS" delete endpointslices -l kubernetes.io/service-name=host-gateway --ignore-not-found 2>/dev/null || true
  "${K[@]}" -n "$NS" delete secret moyai-gateway --ignore-not-found 2>/dev/null || true
  say "Moyai removed from kind. The Postgres volume is kept; drop the namespace to"
  say "remove the data too: kubectl delete namespace $NS"
}

case "$ACTION" in
  up)     up ;;
  status) status ;;
  down)   down ;;
esac
