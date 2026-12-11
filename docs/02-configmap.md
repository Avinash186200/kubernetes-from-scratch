# Step 2. ConfigMap

File: [`k8s/base/02-configmap.yaml`](../k8s/base/02-configmap.yaml)

## What

A ConfigMap named `app-config` with three settings:

| Key | Value | Used for |
|---|---|---|
| `POSTGRES_HOST` | `postgres` | the DNS name of the Postgres Service (step 4) |
| `POSTGRES_PORT` | `5432` | |
| `WORK_MAX_MS` | `200` | upper bound for the `/work` endpoint the load test uses |

The Deployment (step 5) loads all keys as environment variables with
`envFrom.configMapRef`.

## Why

The same image should run in dev, test and prod. What changes between them is
config, so config lives outside the image. The app reads plain environment
variables and knows nothing about Kubernetes.

Rules I follow:

- **Nothing secret in a ConfigMap.** Anyone who can read the namespace can read it.
  Passwords go in a Secret (step 3).
- **Values are strings.** `"5432"` is quoted. YAML would read a bare `5432` as a
  number, and the API server rejects that.
- **Env vars are read once, at start.** Editing the ConfigMap does not change running
  pods. You restart them (`kubectl rollout restart`). Kustomize can make that
  automatic: its `configMapGenerator` adds a content hash to the name, so a change
  rolls the pods. I use that trick for the Secret in step 3.

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/02-configmap.yaml
kubectl --context kind-kfs -n kfs get configmap app-config -o yaml
```

Next: [Step 3. Secret](03-secret.md)
