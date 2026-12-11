#!/usr/bin/env bash
# Restore the database from a dump on the db-backups volume.
#   scripts/restore.sh                         # newest dump (asks first)
#   YES=1 scripts/restore.sh app-<time>.dump   # a named dump, no question
# Writes made after the dump was taken are lost. To stop new writes during the
# restore, scale the app to 0 first and back afterwards (the HPA leaves a
# Deployment alone while it has 0 replicas):
#   kubectl --context kind-kfs -n kfs scale deployment/kfs-app --replicas=0
#   ... restore ...
#   kubectl --context kind-kfs -n kfs scale deployment/kfs-app --replicas=2
# The helper pods reuse the backup job's label, so the NetworkPolicy lets them
# reach Postgres, and the backup job's Secret, so they can log in.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
file="${1:-}"
name_re='^app-[0-9]{8}T[0-9]{6}Z\.dump$'

# Kustomize adds a hash to the Secret's name; read the real name from the CronJob.
secret="$(kn get cronjob db-backup -o jsonpath='{.spec.jobTemplate.spec.template.spec.containers[0].envFrom[0].secretRef.name}')"
image="$(kn get cronjob db-backup -o jsonpath='{.spec.jobTemplate.spec.template.spec.containers[0].image}')"

# run_pod NAME SCRIPT: run SCRIPT in a pod that mounts the backups volume
# read-only, print its output, delete it. Fails if the pod does not succeed.
run_pod() {
  local pod script="$2" phase="" i
  pod="$1-$(date +%s)"
  # shellcheck disable=SC2001  # sed indents every line of a multi-line script
  kn apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: $pod
  labels:
    app.kubernetes.io/name: db-backup
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 70
    runAsGroup: 70
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: main
      image: $image
      envFrom:
        - secretRef: {name: $secret}
      env:
        - {name: PGHOST, value: postgres}
        - {name: FILE, value: "$file"}
      command: ["sh", "-ec"]
      args:
        - |
$(sed 's/^/          /' <<<"$script")
      resources:
        requests: {cpu: 50m, memory: 64Mi}
        limits: {cpu: 500m, memory: 256Mi}
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities: {drop: ["ALL"]}
      volumeMounts:
        - {name: backups, mountPath: /backups, readOnly: true}
  volumes:
    - name: backups
      persistentVolumeClaim: {claimName: db-backups}
YAML
  for ((i = 0; i < 90; i++)); do
    phase="$(kn get pod "$pod" -o jsonpath='{.status.phase}')"
    [[ "$phase" == Succeeded || "$phase" == Failed ]] && break
    sleep 2
  done
  kn logs "pod/$pod" || true
  kn delete pod "$pod" --wait=false >/dev/null
  [[ "$phase" == Succeeded ]]
}

# 1. Decide which dump, and show it before asking anything.
if [[ -z "$file" ]]; then
  file="$(run_pod db-restore-list 'ls -1t /backups/ | grep -E "^app-.*\.dump$" | head -n 1')" \
    || die "could not list /backups"
  [[ -n "$file" ]] || die "no dumps on the db-backups volume; run: make backup"
fi
[[ "$file" =~ $name_re ]] || die "not a dump file name: '$file' (expected app-YYYYMMDDTHHMMSSZ.dump)"
echo "dump to restore: /backups/$file"
echo "WARNING: this replaces the data in namespace $NAMESPACE. Writes made after this"
echo "dump was taken are lost. Scale the app to 0 first to stop new writes (see the"
echo "top of scripts/restore.sh)."

# 2. Confirm.
if [[ "${YES:-}" != "1" ]]; then
  read -r -p "Restore /backups/$file? [y/N] " ok \
    || die "no terminal to confirm on; re-run with YES=1 to restore without asking"
  [[ "$ok" == "y" || "$ok" == "Y" ]] || die "cancelled"
fi

# 3. Restore in one transaction: a failed restore changes nothing.
# shellcheck disable=SC2016  # the variables expand inside the pod, not here
run_pod db-restore '
export PGPASSWORD="$POSTGRES_PASSWORD"
f="/backups/$FILE"
[ -f "$f" ] || { echo "no such dump: $f"; exit 1; }
pg_restore --clean --if-exists --single-transaction --no-owner \
  -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$f"
echo "restored: $f"' || die "restore failed"
