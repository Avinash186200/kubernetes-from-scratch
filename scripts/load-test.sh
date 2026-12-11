#!/usr/bin/env bash
# Drive CPU load through the Ingress and watch the HPA add pods.
#   DURATION=120 CONCURRENCY=8 scripts/load-test.sh
#   EXPECT_SCALE=1 ...   fail unless the HPA scaled above minReplicas (used in CI)
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
DURATION="${DURATION:-120}"
CONCURRENCY="${CONCURRENCY:-8}"
WORK_MS="${WORK_MS:-100}"
py="$(pick_python)"

min="$(kn get hpa kfs-app -o jsonpath='{.spec.minReplicas}')"
say "before: HPA min $min"
kn get hpa kfs-app

PYTHONPATH=app/src "$py" -m kfsapp.loadgen --url "$INGRESS_URL/work?ms=$WORK_MS" \
  --host "$INGRESS_HOST" --duration "$DURATION" --concurrency "$CONCURRENCY" &
load_pid=$!
trap 'kill "$load_pid" 2>/dev/null || true' EXIT

peak="$min"
start=$SECONDS
while kill -0 "$load_pid" 2>/dev/null; do
  sleep 15
  line="$(kn get hpa kfs-app --no-headers 2>/dev/null || true)"
  replicas="$(kn get hpa kfs-app -o jsonpath='{.status.currentReplicas}')"
  ((${replicas:-0} > peak)) && peak="$replicas"
  printf '[%3ss] %s\n' "$((SECONDS - start))" "$line"
done
wait "$load_pid" || die "load generator reported only errors"

say "after"
kn get hpa kfs-app
kn top pods -l app.kubernetes.io/name=kfs-app 2>/dev/null || true
echo "peak replicas during the test: $peak (min $min)"
if [[ "${EXPECT_SCALE:-0}" == "1" ]] && ((peak <= min)); then
  die "the HPA did not scale above $min"
fi
echo "pods scale back down after the 60 s stabilisation window; watch with:"
echo "  kubectl --context $KUBE_CONTEXT -n $NAMESPACE get hpa kfs-app -w"
