#!/usr/bin/env bash
# Run the backup CronJob now, as a one-off Job, and print where the dump went.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh

job="db-backup-manual-$(date +%s)"
kn create job --from=cronjob/db-backup "$job" >/dev/null
if ! kn wait "job/$job" --for=condition=complete --timeout=180s >/dev/null; then
  kn logs "job/$job" >&2 || true
  die "backup job $job did not complete"
fi
kn logs "job/$job"
kn delete job "$job" --wait=false >/dev/null
