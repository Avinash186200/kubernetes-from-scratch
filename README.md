# kubernetes-from-scratch

[![ci](https://github.com/Avinash186200/kubernetes-from-scratch/actions/workflows/ci.yml/badge.svg)](https://github.com/Avinash186200/kubernetes-from-scratch/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Kubernetes 1.35](https://img.shields.io/badge/kubernetes-1.35-blue.svg)
![Python 3.11](https://img.shields.io/badge/python-3.11-blue.svg)

A step-by-step, runnable guide to Kubernetes on a local kind cluster. It takes a small
API and its Postgres database from `docker run` to a Deployment with probes, an
Ingress, autoscaling, a disruption budget, network policies and a backup CronJob, one
object at a time. No cloud account and no real credentials needed.

## Scenario

A small team runs one service on one VM with Docker Compose (the previous repo in
this series,
[docker-compose-production-stack](https://github.com/Avinash186200/docker-compose-production-stack)). Traffic now varies through the day,
and the team wants deploys without downtime and a second machine for failover. They
are moving to Kubernetes, but nobody on the team has run it. Before they touch a paid
cluster, they want to learn each object on a laptop: what it does, why it is there,
and what breaks without it. This repo is that path.

## What you'll learn

| Step | Object | What it gives you |
|---|---|---|
| 0 | [kind cluster](docs/00-setup.md) | a local cluster with ingress-nginx and metrics-server, pinned versions |
| 1 | [Namespace](docs/01-namespace.md) | a boundary, with Pod Security `restricted` enforced |
| 2 | [ConfigMap](docs/02-configmap.md) | config outside the image |
| 3 | [Secret](docs/03-secret.md) | the DB password from a gitignored `.env`, never committed |
| 4 | [StatefulSet + PVC](docs/04-postgres.md) | Postgres with a stable name and its own volume |
| 5 | [Deployment](docs/05-deployment.md) | requests and limits, startup / liveness / readiness probes, non-root, read-only root filesystem |
| 6 | [Service](docs/06-service.md) | one stable address for changing pods |
| 7 | [Ingress](docs/07-ingress.md) | HTTP from outside the cluster |
| 8 | [Rolling update and rollback](docs/08-rolling-update.md) | deploys with zero failed requests; a broken image cannot take the app down |
| 9 | [HorizontalPodAutoscaler](docs/09-hpa.md) | 2 to 5 pods by CPU, with a load test that proves it |
| 10 | [PodDisruptionBudget](docs/10-pdb.md) | node drains keep at least one pod up |
| 11 | [NetworkPolicy](docs/11-networkpolicy.md) | default deny, then only the paths the app needs |
| 12 | [Backup CronJob](docs/12-backup.md) | nightly `pg_dump`, plus a tested restore |
| 13 | [Kustomize overlays](docs/13-kustomize.md) | one base, dev and prod overlays |

Then: [Troubleshooting](docs/troubleshooting.md) (CrashLoopBackOff, ImagePullBackOff,
pending PVCs, failing probes) and [What production adds](docs/production.md).

## How it works

```mermaid
flowchart LR
  U[curl / browser / load generator] -->|"127.0.0.1:8080<br/>Host: kfs.localhost"| IN
  subgraph kind["kind cluster (one node, Kubernetes 1.35)"]
    IN[ingress-nginx] --> SVC[Service kfs-app]
    MS[metrics-server] -.->|CPU| HPA[HPA 2..5]
    HPA -.->|scales| DEP
    subgraph ns["namespace kfs (Pod Security: restricted, default-deny NetworkPolicy)"]
      SVC --> DEP["Deployment kfs-app<br/>FastAPI, uid 10001<br/>probes, limits, PDB"]
      DEP -->|5432| PG[("StatefulSet postgres<br/>PVC data-postgres-0")]
      CJ["CronJob db-backup<br/>pg_dump -Fc"] -->|5432| PG
      CJ --> BK[(PVC db-backups)]
      CM[ConfigMap app-config] -.-> DEP
      SEC[Secret app-db<br/>from .env] -.-> DEP
      SEC -.-> PG
      SEC -.-> CJ
    end
  end
```

The app is a small notes API ([`app/`](app/)): `GET /` names the version and the pod
that answered, `/healthz` is liveness, `/readyz` checks Postgres, `/notes` reads and
writes, and `/work?ms=N` burns CPU on purpose so the autoscaler has something to do.
The image is multi-stage and runs as uid 10001.

## Results

Measured on one Windows laptop: Docker Desktop (engine 29.7.2), kind v0.33.0,
Kubernetes 1.35.8. Data is the app's own demo notes and synthetic load from the
included load generator, nothing else. Every timing and request count below is **one
run on one laptop**, not an average. The step pages in `docs/` quote other single
runs, so their numbers differ a little.

Kubernetes 1.35.8 is the 1.35 node image that kind v0.33.0 publishes. The latest
1.35 patch is 1.35.12; kind has no image for it yet, so I stay on 1.35.8.

| Check | Command | Result |
|---|---|---|
| Create cluster + ingress-nginx + metrics-server | `make cluster-up` | 2 min 33 s first time (image pulls), 1 min 9 s after |
| App image size (multi-stage, non-root) | `docker image ls kfs-app:dev` | 65.7 MB compressed (content size, containerd image store); 275 MB unpacked on disk; runs as uid 10001 |
| Apply the dev overlay and wait for ready | `make deploy` | 12 s, one run, with the app and Postgres images already on the node |
| Smoke test: Ingress, non-root, root filesystem mounted `ro`, HPA metrics, Postgres's NetworkPolicy, backup and restore | `make test` | `SMOKE OK`; a probe pod given egress to Postgres is refused by Postgres's ingress rule: `blocked: TimeoutError`; restore brought back the pre-backup note and dropped the later one |
| The smoke test can fail (mutation checks) | `readOnlyRootFilesystem: false`, then `make test`; Postgres policy set to `ingress: [{}]`, then `make test` | both fail as they should: `root filesystem is not mounted read-only`, and `CONNECTED: the policy did not block` |
| Rolling update to v2, broken image, rollback, re-apply | `make rollout-demo` | one run: 233 background requests through the Ingress, **0 failed**; broken rollout stalled in `ImagePullBackOff` while both old pods kept serving |
| HPA under load (8 threads, `/work?ms=100`, 120 s) | `make load-test` | one run: 2 to 5 pods about 60 s after load started; 5181 requests, 0 errors, p50 171 ms, p95 308 ms; all 5 pods answered |
| HPA scale-down after load | `kubectl describe hpa kfs-app` | back to 2 pods about 1 to 2 min after load stopped (60 s window) |
| Schema validation, strict, Kubernetes 1.35.8 | `make validate` | base, dev, prod: 19 resources each, 0 invalid |
| Python tests (API, load generator, manifest rules) | `make unit` | 45 passed |
| Static checks | `make lint`, `shellcheck -x scripts/*.sh`, hadolint | clean |

The first HPA readings say `cpu: <unknown>` for 30 to 45 s, because the pods are new and
metrics-server has not scraped them yet. Utilisation stays above target at 5 pods,
because 5 is `maxReplicas` and each pod sits at its 500m CPU limit.

## Key concepts

Pod Security Admission · requests vs limits · startup vs liveness vs readiness ·
why liveness must not check the database · `maxSurge` / `maxUnavailable` ·
`rollout undo` vs fixing git · StatefulSet identity and `volumeClaimTemplates` ·
headless Services · Ingress classes and Host routing · HPA utilisation relative to
requests and the scale-down window · voluntary vs involuntary disruptions ·
default-deny NetworkPolicy and the DNS allow · CronJob `concurrencyPolicy` and
`timeZone` · kustomize generators with content hashes · kubeconform strict mode ·
`kind load` instead of a registry.

## Quick start

You need Docker, [kind](https://kind.sigs.k8s.io/), kubectl, make, bash and Python
3.11 (details in [docs/00-setup.md](docs/00-setup.md); on Windows use Git Bash or WSL).

```bash
git clone https://github.com/Avinash186200/kubernetes-from-scratch.git && cd kubernetes-from-scratch
make cluster-up        # kind cluster + ingress-nginx + metrics-server
make build load        # build the image, copy it into the kind node
make deploy            # k8s/base/.env from the example, apply the dev overlay, wait
make test              # smoke test through the Ingress
```

Then try it:

```bash
curl -H 'Host: kfs.localhost' http://127.0.0.1:8080/
make rollout-demo      # update, broken update, rollback, while counting failed requests
make load-test         # watch the HPA go from 2 to 5 pods
make cluster-down      # delete everything
```

To build it up by hand, one object at a time, follow [BUILD_GUIDE.md](BUILD_GUIDE.md).
`make help` lists every target.

## Layout

```
app/                      FastAPI notes service, load generator, Dockerfile, unit tests
k8s/base/                 01-namespace ... 12-backup-cronjob, kustomization, .env.example
k8s/overlays/dev/         what make deploy and CI apply
k8s/overlays/prod/        the shape a real cluster would get (built and validated, not applied)
kind/cluster.yaml         one-node kind cluster, node image pinned by digest
kind/addons/              ingress-nginx and metrics-server at pinned versions
scripts/                  cluster-up, deploy, smoke-test, rollout-demo, load-test,
                          backup, restore, install-tools, versions.sh
tests/test_manifests.py   cross-object rules kubeconform cannot check
docs/                     one page per step, troubleshooting, what production adds
BUILD_GUIDE.md            the order to read and apply the steps
.github/workflows/ci.yml  static checks, then an end-to-end run on kind
```

## Limitations

- **One node.** I cannot show a real node drain or topology spread on it. The PDB and
  the prod overlay's spread constraints are validated, not exercised. A multi-node
  config is on the [roadmap](ROADMAP.md).
- **ingress-nginx is retired.** The project stopped in March 2026; v1.15.1 is its last
  release and gets no security fixes. I use it because the Ingress API is what most
  existing clusters run. A new cluster should use a Gateway API implementation.
- **Postgres is a single pod.** No replica, no failover. Fine to learn StatefulSets;
  for real data, use a managed database or an operator.
- **Backups stay in the cluster.** The dumps sit on a PVC next to the database. They are
  not copied off-cluster or encrypted.
- **The Secret comes from a local `.env` file**, and is only base64-encoded in the
  cluster. That is a learning setup, not a secrets strategy. See
  [production.md](docs/production.md).
- **The prod overlay is never applied.** CI builds it and validates the schema; its
  image, host and storage values are examples.
- **CPU-based autoscaling suits this app** because `/work` is CPU-bound by design. Most
  real APIs wait on I/O and should scale on request rate or queue length.
- **Timings come from one laptop.** Yours will differ, and the CI runner's will too.

## License

MIT. See [LICENSE](LICENSE).
