#!/usr/bin/env bash
# Restore the database from a dump on the db-backups volume.
#   scripts/restore.sh                         # newest dump (asks first)
#   YES=1 scripts/restore.sh app-<time>.dump   # a named dump, no question
# The restore pod reuses the backup job's label, so the NetworkPolicy lets it
# reach Postgres, and the backup job's Secret, so it can log in.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
file="${1:-}"

if [[ "${YES:-}" != "1" ]]; then
  read -r -p "Replace the data in namespace $NAMESPACE with ${file:-the newest dump}? [y/N] " ok
  [[ "$ok" == "y" || "$ok" == "Y" ]] || die "cancelled"
fi

# Kustomize adds a hash to the Secret's name; read the real name from the CronJob.
secret="$(kn get cronjob db-backup -o jsonpath='{.spec.jobTemplate.spec.template.spec.containers[0].envFrom[0].secretRef.name}')"
image="$(kn get cronjob db-backup -o jsonpath='{.spec.jobTemplate.spec.template.spec.containers[0].image}')"
pod="db-restore-$(date +%s)"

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
    - name: pg-restore
      image: $image
      envFrom:
        - secretRef: {name: $secret}
      env:
        - {name: PGHOST, value: postgres}
        - {name: FILE, value: "$file"}
      command: ["sh", "-ec"]
      args:
        - |
          export PGPASSWORD="\$POSTGRES_PASSWORD"
          f="\${FILE:+/backups/\$FILE}"
          f="\${f:-\$(ls -1t /backups/*.dump | head -n 1)}"
          [ -f "\$f" ] || { echo "no dump found: \$f"; exit 1; }
          pg_restore --clean --if-exists --single-transaction --no-owner \
            -U "\$POSTGRES_USER" -d "\$POSTGRES_DB" "\$f"
          echo "restored: \$f"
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

phase=""
for _ in $(seq 1 90); do
  phase="$(kn get pod "$pod" -o jsonpath='{.status.phase}')"
  [[ "$phase" == Succeeded || "$phase" == Failed ]] && break
  sleep 2
done
kn logs "pod/$pod" || true
kn delete pod "$pod" --wait=false >/dev/null
[[ "$phase" == Succeeded ]] || die "restore pod ended as '$phase'"
