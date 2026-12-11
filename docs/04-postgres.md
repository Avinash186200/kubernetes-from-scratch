# Step 4. Postgres as a StatefulSet

File: [`k8s/base/04-postgres.yaml`](../k8s/base/04-postgres.yaml)

## What

Three objects:

1. A **headless Service** `postgres` (`clusterIP: None`). It gives the pod the stable
   DNS name `postgres-0.postgres.kfs.svc`, and `postgres` resolves to it inside the
   namespace.
2. A **ConfigMap** `postgres-init` with the `CREATE TABLE` script. It is mounted at
   `/docker-entrypoint-initdb.d`, so the official image runs it once, on an empty
   data directory.
3. A **StatefulSet** `postgres` with one replica and a `volumeClaimTemplate` that asks
   for a 1 GiB PersistentVolumeClaim called `data-postgres-0`.

## Why a StatefulSet and not a Deployment

A Deployment treats pods as interchangeable. A database pod is not. A StatefulSet
gives each pod:

- a fixed name (`postgres-0`), not a random suffix;
- its own PVC, which stays bound to that name. If the pod is deleted, the new
  `postgres-0` gets the same volume back;
- ordered start and stop.

On kind, the PVC is served by the built-in `local-path` provisioner (storage class
`standard`). It is a folder on the node. That is fine to learn with, and it means
the data dies with the cluster.

## Other choices in the file

- **`PGDATA` is a subfolder** of the mount. Some volume types put a `lost+found`
  folder at the root, and `initdb` refuses a non-empty folder.
- **Runs as uid 70**, the `postgres` user in the Alpine image, with all capabilities
  dropped. The namespace's Pod Security rule (step 1) requires it.
- **Probes use `pg_isready`.** The startup probe allows up to 2 minutes for the first
  `initdb`. Liveness is lenient (6 failures × 10 s), because restarting a database
  that is only slow makes things worse.
- **No PodDisruptionBudget** for Postgres. With one replica, a PDB of
  `maxUnavailable: 0` would block every node drain forever. One replica is a single
  point of failure. I say so plainly in [production.md](production.md).

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/04-postgres.yaml
kubectl --context kind-kfs -n kfs rollout status statefulset/postgres
kubectl --context kind-kfs -n kfs get pvc
# NAME              STATUS   VOLUME     CAPACITY   ACCESS MODES   STORAGECLASS
# data-postgres-0   Bound    pvc-...    1Gi        RWO            standard
```

Prove the data survives the pod:

```bash
kubectl --context kind-kfs -n kfs exec postgres-0 -- psql -U app -d app -c "INSERT INTO notes (text) VALUES ('survives')"
kubectl --context kind-kfs -n kfs delete pod postgres-0
kubectl --context kind-kfs -n kfs rollout status statefulset/postgres
kubectl --context kind-kfs -n kfs exec postgres-0 -- psql -U app -d app -c "SELECT text FROM notes"
```

Next: [Step 5. Deployment](05-deployment.md)
