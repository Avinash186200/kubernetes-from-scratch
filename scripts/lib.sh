# Shared helpers for the scripts. Source it; do not run it.
# shellcheck shell=bash

# shellcheck source=scripts/versions.sh
source "$(dirname "${BASH_SOURCE[0]}")/versions.sh"

CLUSTER_NAME="${CLUSTER_NAME:-kfs}"
# Every kubectl call names the context, so these scripts can never touch
# another cluster in your kubeconfig by accident.
KUBE_CONTEXT="${KUBE_CONTEXT:-kind-${CLUSTER_NAME}}"
NAMESPACE="${NAMESPACE:-kfs}"
IMAGE="${IMAGE:-kfs-app:dev}"
INGRESS_URL="${INGRESS_URL:-http://127.0.0.1:8080}"
INGRESS_HOST="${INGRESS_HOST:-kfs.localhost}"

k() { kubectl --context "$KUBE_CONTEXT" "$@"; }
kn() { kubectl --context "$KUBE_CONTEXT" -n "$NAMESPACE" "$@"; }

# curl through the Ingress, with the Host header the Ingress rule expects.
icurl() { curl -fsS --max-time 5 -H "Host: ${INGRESS_HOST}" "$@"; }

say() { printf '\n== %s\n' "$*"; }
die() { echo "FAIL: $*" >&2; exit 1; }

# retry N SECONDS cmd...: run cmd until it succeeds, at most N times.
retry() {
  local n="$1" pause="$2" i
  shift 2
  for ((i = 1; i <= n; i++)); do
    "$@" && return 0
    sleep "$pause"
  done
  return 1
}

pick_python() {
  local p
  for p in "${PYTHON:-}" python3 python; do
    [[ -n "$p" ]] && "$p" -c 'import sys; sys.exit(sys.version_info < (3, 11))' 2>/dev/null && { echo "$p"; return; }
  done
  die "Python 3.11+ not found; set PYTHON=/path/to/python"
}
