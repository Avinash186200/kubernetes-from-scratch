# Step 3. Secret

Files: [`k8s/base/.env.example`](../k8s/base/.env.example) and the
`secretGenerator` in [`k8s/base/kustomization.yaml`](../k8s/base/kustomization.yaml)

## What

A Secret named `app-db` that holds `POSTGRES_DB`, `POSTGRES_USER` and
`POSTGRES_PASSWORD`. Postgres uses it to create the database. The app and the backup
job use it to log in.

There is no Secret YAML in this repo, on purpose. The Secret is built from a local
`.env` file that git ignores:

```bash
make env     # cp k8s/base/.env.example k8s/base/.env, only if .env does not exist
# now edit k8s/base/.env and change POSTGRES_PASSWORD
```

## Why

- **A Secret is not encrypted.** The values are only base64-encoded. Anyone who can
  `kubectl get secret` can read them, and anyone who can read your git history can
  read a committed one. So the real values never go in git. Only the example file
  does, with a placeholder.
- **Separate from the ConfigMap**, so RBAC can let people read config but not
  passwords.
- **Generated, with a hash.** Kustomize names it `app-db-<hash of content>` and
  rewrites every reference to match. When the password changes, the name changes, so
  the Deployment's pod template changes and the pods roll. Without the hash, pods
  keep the old value until someone restarts them.

CI copies the example file. It never sees a real password.

## Run it (by hand)

Without kustomize, create it straight from the same file:

```bash
make env
kubectl --context kind-kfs -n kfs create secret generic app-db --from-env-file=k8s/base/.env
kubectl --context kind-kfs -n kfs get secret app-db -o jsonpath='{.data.POSTGRES_USER}' | base64 -d; echo
```

The last command prints the user name. That is the point: base64 is not protection.

## In production

Don't keep a `.env` file at all. Use a secrets manager and sync it into the cluster
(External Secrets Operator), or encrypt the Secret in git (Sealed Secrets, SOPS). Also
turn on encryption at rest for Secrets in etcd. See [production.md](production.md).

Next: [Step 4. Postgres as a StatefulSet](04-postgres.md)
