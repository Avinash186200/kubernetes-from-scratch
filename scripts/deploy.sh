#!/usr/bin/env bash
# Apply an overlay (default: dev) and wait until Postgres and the app are ready.
#   scripts/deploy.sh            # k8s/overlays/dev
#   OVERLAY=prod scripts/deploy.sh   # only on a real cluster; see docs/production.md
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
overlay="${OVERLAY:-dev}"

[[ -f k8s/base/.env ]] || die "k8s/base/.env missing; run: make env"

say "applying k8s/overlays/$overlay to context $KUBE_CONTEXT"
# The ingress-nginx admission webhook can refuse the Ingress for a few seconds
# right after the controller starts, so retry the apply.
retry 10 6 k apply -k "k8s/overlays/$overlay" || die "kubectl apply failed"

say "waiting for rollouts"
kn rollout status statefulset/postgres --timeout=240s
kn rollout status deployment/kfs-app --timeout=240s
kn get pods,svc,ingress,hpa,pdb
