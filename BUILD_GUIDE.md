# Build guide: Kubernetes from scratch, step by step

This guide builds the app's Kubernetes setup one object at a time. Each step has its
own page in [`docs/`](docs/) that says what the object is, why it is there, and how
to try it. You need about two hours. Everything runs on a local kind cluster.

## Before you start

Read [Step 0. Setup](docs/00-setup.md). In short:

```bash
make cluster-up                        # kind cluster + ingress-nginx + metrics-server
make build load IMAGE=kfs-app:1.0.0    # the tag the base manifests use
make env                               # k8s/base/.env from the example; change the password
```

## The steps

Apply each file by hand, in order, and read its page. Every command uses
`--context kind-kfs` and namespace `kfs`.

| Step | Page | Apply |
|---|---|---|
| 1 | [Namespace + Pod Security](docs/01-namespace.md) | `kubectl --context kind-kfs apply -f k8s/base/01-namespace.yaml` |
| 2 | [ConfigMap](docs/02-configmap.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/02-configmap.yaml` |
| 3 | [Secret](docs/03-secret.md) | `kubectl --context kind-kfs -n kfs create secret generic app-db --from-env-file=k8s/base/.env` |
| 4 | [Postgres StatefulSet + PVC](docs/04-postgres.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/04-postgres.yaml` |
| 5 | [Deployment: resources, probes, security](docs/05-deployment.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/05-deployment.yaml` |
| 6 | [Service](docs/06-service.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/06-service.yaml` |
| 7 | [Ingress](docs/07-ingress.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/07-ingress.yaml` |
| 8 | [Rolling update and rollback](docs/08-rolling-update.md) | nothing new; `make rollout-demo` after step 13 |
| 9 | [HorizontalPodAutoscaler](docs/09-hpa.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/09-hpa.yaml` |
| 10 | [PodDisruptionBudget](docs/10-pdb.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/10-pdb.yaml` |
| 11 | [NetworkPolicy](docs/11-networkpolicy.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/11-networkpolicy.yaml` |
| 12 | [Backup CronJob](docs/12-backup.md) | `kubectl --context kind-kfs -n kfs apply -f k8s/base/12-backup-cronjob.yaml` |
| 13 | [Kustomize base and overlays](docs/13-kustomize.md) | `make deploy` |

## Step 13 replaces the hand-made objects

At step 13, start clean, so the objects come from kustomize only:

```bash
kubectl --context kind-kfs delete namespace kfs    # also deletes the PVCs and their data
make build load deploy test
make rollout-demo
make load-test
```

## When something breaks

[Troubleshooting](docs/troubleshooting.md) covers CrashLoopBackOff, ImagePullBackOff,
pending PVCs and failing probes. [What production adds](docs/production.md) covers
what a real cluster needs around these manifests.
