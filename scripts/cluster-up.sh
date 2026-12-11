#!/usr/bin/env bash
# Create the kind cluster (if it does not exist) and install ingress-nginx and
# metrics-server at the versions pinned in scripts/versions.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh

have() { command -v "$1" >/dev/null 2>&1 || die "$1 not found on PATH (see docs/00-setup.md)"; }
have docker
have kind
have kubectl

if grep -qx "$CLUSTER_NAME" < <(kind get clusters 2>/dev/null); then
  say "cluster $CLUSTER_NAME already exists"
else
  say "creating kind cluster $CLUSTER_NAME (Kubernetes $KUBERNETES_VERSION)"
  kind create cluster --name "$CLUSTER_NAME" --config kind/cluster.yaml --wait 180s
fi
k cluster-info

say "installing add-ons: ingress-nginx $INGRESS_NGINX_VERSION, metrics-server $METRICS_SERVER_VERSION"
k apply -k kind/addons
k -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=240s
k -n kube-system rollout status deployment/metrics-server --timeout=240s

say "cluster ready"
k get nodes -o wide
