# Step 12. Database backup with a CronJob

File: [`k8s/base/12-backup-cronjob.yaml`](../k8s/base/12-backup-cronjob.yaml)

## What

- A PVC `db-backups` (1 GiB) to hold the dumps.
- A CronJob `db-backup` that runs at 02:00 UTC. Each run starts a Job, which starts a
  pod that runs `pg_dump -Fc` against the `postgres` Service, writes
  `/backups/app-<UTC time>.dump`, and deletes dumps older than 7 days.

In the dev overlay the CronJob is `suspend: true`. It never fires on its own on a
laptop; I start it by hand.

## Why these settings

| Setting | Why |
|---|---|
| `timeZone: Etc/UTC` | "02:00" means the same thing on every cluster |
| `concurrencyPolicy: Forbid` | a slow dump must not overlap the next one |
| `startingDeadlineSeconds: 600` | if the controller was down at 02:00, run late, but not hours late |
| `backoffLimit: 2`, `activeDeadlineSeconds: 600` | retry twice, then fail visibly instead of hanging |
| `successfulJobsHistoryLimit: 3` | keep a few finished Jobs, so their logs can be read |
| same `postgres:16.16-alpine` image | `pg_dump` must not be older than the server |
| write to `.tmp`, then `mv` | a half-written file never looks like a good dump |
| `trap` removes the `.tmp`; stale `.tmp` files older than 15 min are deleted | a failed or killed run does not leave junk on the volume |

The Job pod gets the password from the same `app-db` Secret. It runs as uid 70 with
a read-only root filesystem, and a NetworkPolicy lets it reach Postgres and nothing
else.

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/12-backup-cronjob.yaml
kubectl --context kind-kfs -n kfs create job --from=cronjob/db-backup db-backup-manual
kubectl --context kind-kfs -n kfs wait job/db-backup-manual --for=condition=complete --timeout=120s
kubectl --context kind-kfs -n kfs logs job/db-backup-manual
# backup written: /backups/app-20261211T062726Z.dump (2719 bytes)
```

## Restore

```bash
make backup                           # scripts/backup.sh: a one-off Job from the CronJob
make restore                          # scripts/restore.sh: newest dump, asks first
make restore FILE=app-20261211T062726Z.dump
```

[`scripts/restore.sh`](../scripts/restore.sh) first works out which dump it will use
(the newest, or `FILE`, which must look like `app-YYYYMMDDTHHMMSSZ.dump`) and prints
it. Then it asks. Without a terminal it stops and tells you to set `YES=1`. Then it
starts a pod that mounts the `db-backups` volume read-only and runs
`pg_restore --clean --if-exists --single-transaction`. One transaction means a failed
restore changes nothing.

**Anything written after the dump is lost.** To stop new writes during the restore,
scale the app to 0 first (the HPA leaves a Deployment alone while it has 0 replicas),
and back to 2 after:

```bash
kubectl --context kind-kfs -n kfs scale deployment/kfs-app --replicas=0
make restore
kubectl --context kind-kfs -n kfs scale deployment/kfs-app --replicas=2
```

Two more details:

- The pod carries the backup job's label, `app.kubernetes.io/name: db-backup`. Without
  it, the NetworkPolicy from step 11 would block the pod from Postgres.
- Kustomize put a hash on the Secret's name, so the script reads the real name from
  the CronJob instead of guessing.

`make test` proves the round trip: it writes a note, takes a backup, writes a second
note, restores, and checks that the first note is there and the second is gone.

```
== backup and restore round trip
backup written: /backups/app-20261211T063908Z.dump (2736 bytes)
restored: /backups/app-20261211T063908Z.dump
after restore: 'smoke-1796971138' is back, 'after-backup-1796971153' is gone
```

## Limits of this setup

The dump sits on a volume **in the same cluster** as the database. If the cluster
goes, so do the backups. A real setup copies each dump off the cluster (object
storage with versioning), encrypts it, and tests a restore on a schedule. See
[production.md](production.md).

Next: [Step 13. Kustomize overlays](13-kustomize.md)
