#!/usr/bin/env bash
# End-to-end checks against the running dev deployment:
#   app reachable through the Ingress, reads and writes hit Postgres,
#   pods run as non-root on a read-only filesystem, the HPA sees metrics,
#   a NetworkPolicy blocks an unlabelled pod from Postgres, and a backup can be
#   restored.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh

fail() {
  echo "SMOKE FAIL: $*" >&2
  kn get pods -o wide >&2 || true
  kn get events --sort-by=.lastTimestamp 2>/dev/null | tail -20 >&2 || true
  exit 1
}

say "through the Ingress ($INGRESS_URL, Host: $INGRESS_HOST)"
body="$(retry 20 3 icurl "$INGRESS_URL/")" || fail "GET / through the Ingress"
echo "$body"
grep -q '"service":"kfsapp"' <<<"$body" || fail "GET / did not reach the app"
grep -q '"ready"' <<<"$(icurl "$INGRESS_URL/readyz")" || fail "readyz is not ready"

say "write and read a note"
stamp="smoke-$(date +%s)"
icurl -X POST -H 'content-type: application/json' -d "{\"text\":\"$stamp\"}" \
  "$INGRESS_URL/notes" >/dev/null || fail "POST /notes"
grep -q "$stamp" <<<"$(icurl "$INGRESS_URL/notes?limit=5")" || fail "note not read back"

say "container hardening"
uid="$(kn exec deploy/kfs-app -c app -- id -u)"
[[ "$uid" == "10001" ]] || fail "app runs as uid $uid, expected 10001"
# Read the mount table, not a write test: a write to a root-owned folder fails
# for a non-root user even when the filesystem itself is writable.
kn exec deploy/kfs-app -c app -- sh -c "grep -Eq '^[^ ]+ / [^ ]+ ro[ ,]' /proc/mounts" \
  || fail "app root filesystem is not mounted read-only"
echo "uid $uid, root filesystem mounted read-only"

say "HPA has CPU metrics (metrics-server works)"
hpa_cpu() { kn get hpa kfs-app -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}'; }
hpa_has_metric() { [[ -n "$(hpa_cpu)" ]]; }
retry 40 5 hpa_has_metric || fail "HPA has no CPU metric after 200 s"
echo "current CPU utilisation: $(hpa_cpu)% of request; replicas: $(kn get hpa kfs-app -o jsonpath='{.status.currentReplicas}')"

say "NetworkPolicy: Postgres refuses a pod that is not the app or the backup"
# Test-only policy: give the probe pod egress to Postgres, so the only rule that
# can block it is Postgres's own ingress policy (postgres-from-app-and-backup).
kn delete pod np-probe --ignore-not-found --wait=true >/dev/null
kn apply -f - >/dev/null <<YAML
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: test-np-probe-egress
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/name: np-probe
  policyTypes: ["Egress"]
  egress:
    - to:
        - podSelector:
            matchLabels:
              app.kubernetes.io/name: postgres
      ports:
        - protocol: TCP
          port: 5432
YAML
kn apply -f - <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: np-probe
  labels:
    app.kubernetes.io/name: np-probe
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 10001
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: probe
      image: $IMAGE
      imagePullPolicy: IfNotPresent
      command: ["python", "-c"]
      args:
        - |
          import socket, sys
          try:
              addr = socket.getaddrinfo("postgres", 5432)[0][4]
          except OSError as exc:
              print("DNS lookup failed, so the test proves nothing:", exc)
              sys.exit(2)
          try:
              socket.create_connection(addr[:2], timeout=5).close()
          except OSError as exc:
              print("blocked:", type(exc).__name__)
              sys.exit(0)
          print("CONNECTED: the policy did not block")
          sys.exit(1)
      resources:
        requests: {cpu: 10m, memory: 32Mi}
        limits: {cpu: 100m, memory: 64Mi}
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities: {drop: ["ALL"]}
YAML
probe_ok=1
kn wait pod/np-probe --for=jsonpath='{.status.phase}'=Succeeded --timeout=90s >/dev/null || probe_ok=0
kn logs pod/np-probe || true
kn delete pod np-probe --wait=false >/dev/null
kn delete networkpolicy test-np-probe-egress --ignore-not-found >/dev/null
((probe_ok)) || fail "probe pod reached Postgres, or did not finish"

say "backup and restore round trip"
# The note written above ($stamp) is in the backup; a note written after it is not.
has_note() { grep -q "$1" <<<"$(icurl "$INGRESS_URL/notes?limit=100")"; }
out="$(bash scripts/backup.sh)" || fail "backup"
echo "$out"
grep -q '^backup written: /backups/app-' <<<"$out" || fail "backup job did not report a dump"
later="after-backup-$(date +%s)"
icurl -X POST -H 'content-type: application/json' -d "{\"text\":\"$later\"}" \
  "$INGRESS_URL/notes" >/dev/null || fail "POST after backup"
has_note "$later" || fail "note written after the backup is not visible"
YES=1 bash scripts/restore.sh || fail "restore"
has_note "$stamp" || fail "note from before the backup is missing after restore"
if has_note "$later"; then fail "note written after the backup survived the restore"; fi
echo "after restore: '$stamp' is back, '$later' is gone"

echo
echo "SMOKE OK"
