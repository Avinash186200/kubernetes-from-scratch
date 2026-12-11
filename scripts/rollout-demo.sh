#!/usr/bin/env bash
# Rolling update and rollback, end to end, while a background loop keeps
# calling the app through the Ingress and counts failed requests.
#
#   1. roll out a new version (NEW_IMAGE, built and loaded by `make rollout-demo`)
#   2. roll out a broken image: the rollout stalls, old pods keep serving
#   3. kubectl rollout undo
#   4. re-apply the dev overlay, so the cluster matches git again
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
NEW_IMAGE="${NEW_IMAGE:-kfs-app:dev-v2}"
NEW_VERSION="${NEW_VERSION:-1.1.0}"
OLD_VERSION="${OLD_VERSION:-1.0.0}" # what the dev overlay runs
BAD_IMAGE="kfs-app:does-not-exist"

version() { icurl "$INGRESS_URL/" | sed -n 's/.*"version":"\([^"]*\)".*/\1/p'; }
# Old pods keep answering for a few seconds after a rollout finishes (preStop
# sleep while the Ingress drops them), so poll until three answers in a row match.
wait_version() {
  local want="$1" streak=0 i got
  for ((i = 0; i < 60 && streak < 3; i++)); do
    got="$(version || true)"
    if [[ "$got" == "$want" ]]; then streak=$((streak + 1)); else streak=0; sleep 0.5; fi
  done
  echo "version: $got"
  ((streak >= 3)) || die "expected version $want, got $got"
}
# Record why a revision exists; `kubectl rollout history` shows it. Run it after
# the change, so it lands on the new ReplicaSet.
cause() { kn annotate deployment/kfs-app kubernetes.io/change-cause="$*" --overwrite >/dev/null; }

# Background traffic: one request every 0.2 s; log the HTTP code of each.
codes="$(mktemp)"
traffic() {
  while :; do
    curl -s -o /dev/null -w '%{http_code}\n' --max-time 3 -H "Host: ${INGRESS_HOST}" "$INGRESS_URL/" >>"$codes" || true
    sleep 0.2
  done
}
traffic &
traffic_pid=$!
cleanup() { kill "$traffic_pid" 2>/dev/null || true; rm -f "$codes"; }
trap cleanup EXIT
report() {
  local total bad
  total="$(wc -l <"$codes" | tr -d ' ')"
  bad="$(grep -vc '^200$' "$codes" || true)"
  echo "background requests so far: $total, failed: $bad"
}

say "1. current state"
echo "version: $(version)"
kn rollout history deployment/kfs-app

say "2. roll out $NEW_IMAGE (expect version $NEW_VERSION)"
kn set image deployment/kfs-app app="$NEW_IMAGE"
cause "set image $NEW_IMAGE"
kn rollout status deployment/kfs-app --timeout=180s
wait_version "$NEW_VERSION"
report

say "3. roll out a broken image ($BAD_IMAGE): the rollout should stall"
kn set image deployment/kfs-app app="$BAD_IMAGE"
cause "set image $BAD_IMAGE"
if kn rollout status deployment/kfs-app --timeout=45s; then
  die "the broken rollout finished; it should not have"
fi
kn get pods -l app.kubernetes.io/name=kfs-app
echo "maxUnavailable is 0, so the old pods still serve. version: $(version)"
report

say "4. roll back"
kn rollout history deployment/kfs-app
kn rollout undo deployment/kfs-app
cause "rollout undo"
kn rollout status deployment/kfs-app --timeout=180s
wait_version "$NEW_VERSION"
kn rollout history deployment/kfs-app

say "5. back to what git says (re-apply the dev overlay)"
k apply -k k8s/overlays/dev >/dev/null
cause "kubectl apply -k k8s/overlays/dev"
kn rollout status deployment/kfs-app --timeout=180s
wait_version "$OLD_VERSION"

sleep 1
say "result"
report
bad="$(grep -vc '^200$' "$codes" || true)"
[[ "$bad" == "0" ]] || die "$bad background requests failed during the rollouts"
echo "ROLLOUT DEMO OK: no failed requests during two rollouts and a rollback"
