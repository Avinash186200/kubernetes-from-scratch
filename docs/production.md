# What production adds

This repo runs on one laptop. The manifests are written the way I would write them for a
real cluster, but a real cluster needs more around them. Here is what I would add, and
why. I name tools only to make the idea concrete; most have good alternatives.

## The cluster itself

- **A managed control plane.** Running etcd and the API server yourself is a full-time
  job. Every big cloud provider offers managed Kubernetes. You still own the nodes'
  configuration, upgrades, and what runs on them.
- **Several nodes across zones.** One node is one failure away from an outage. The prod
  overlay's `topologySpreadConstraints` only help if there are nodes in more than one
  zone to spread across.
- **Node autoscaling.** The HPA (step 9) adds pods. When the nodes are full, those
  pods wait in `Pending`. A node autoscaler (Cluster Autoscaler, Karpenter) adds nodes
  for them and removes empty ones. It drains nodes through the Eviction API, which is
  why the PDB in step 10 matters.
- **Upgrades on a schedule.** Kubernetes minor versions get about a year of patches.
  Plan a minor upgrade at least once a year, and test it on a non-production cluster
  first.

## Getting changes in

- **Images from CI, pinned by digest.** CI builds the image, scans it, pushes it to a
  registry, and the manifest refers to `image@sha256:...`. A tag can be moved; a
  digest cannot.
- **GitOps.** A controller in the cluster (Argo CD, Flux) watches a git repo and
  applies the overlay. Git becomes the single record of what runs. A rollback is a
  `git revert`. Manual `kubectl apply` and `rollout undo` (step 8) become emergency
  tools, and the controller reports the drift they cause.
- **Progressive delivery.** For risky changes, send a small share of traffic to the new
  version first and promote it only if error rates stay flat (Argo Rollouts, Flagger).
  The rolling update in step 8 is the simple version of this idea.

## Traffic

- **Gateway API instead of ingress-nginx.** The ingress-nginx project was retired in
  March 2026 and gets no more security fixes. On a new cluster I would use a Gateway
  API implementation. The Service, probes and app do not change.
- **Real TLS.** A certificate controller (cert-manager) gets and renews certificates
  from a CA and stores them as the `kfs-tls` Secret the prod overlay refers to.
- **A cloud load balancer** in front of the gateway, with the provider's firewall and
  DDoS protection.

## Secrets

- **A secrets manager**, not a `.env` file. Keep the values in a cloud secrets manager
  or Vault, and sync them into Kubernetes Secrets with External Secrets Operator. Or
  encrypt them in git with Sealed Secrets or SOPS.
- **Encryption at rest for etcd**, so a copy of the etcd data does not leak every
  Secret.
- **Workload identity.** Pods get short-lived cloud credentials through their service
  account, instead of long-lived keys in a Secret.
- **RBAC** that lets most people read workloads but not Secrets.

## Data

- **A managed database, usually.** Postgres in a StatefulSet (step 4) works, but you
  own failover, replication, upgrades and backups. A managed database does those for
  you. If it must run in the cluster, use an operator (CloudNativePG, for example)
  that handles replicas, failover and point-in-time recovery.
- **Off-cluster, tested backups.** The CronJob in step 12 writes to a volume in the
  same cluster. Real backups go to object storage in another account or region, are
  encrypted, and are restored on a schedule to prove they work.
- **Volume snapshots** from the storage provider, in addition to logical dumps.

## Seeing what happens

- **Metrics**: Prometheus (or a managed equivalent) scraping the app, kube-state-metrics
  and the nodes, with dashboards and alerts on error rate, latency and saturation.
- **Logs**: shipped off the nodes to a central store. `kubectl logs` only shows what is
  still on the node.
- **Traces**: OpenTelemetry in the app, for requests that cross services.
- **Alerts on the cluster itself**: pods in `CrashLoopBackOff`, PVCs near full, nodes
  `NotReady`, certificates close to expiry, HPA stuck at `maxReplicas`.

## Policy and supply chain

- **Admission policies** (Kyverno, Gatekeeper, or built-in ValidatingAdmissionPolicy)
  that reject what the tests in this repo only check: images without a digest,
  containers without limits, `latest` tags.
- **Image scanning and signing.** Scan in CI, sign the image, and only admit signed
  images.
- **Pod Security `restricted`** on every application namespace, as in step 1.
- **NetworkPolicy everywhere**, as in step 11, with a CNI that enforces it.

## Cost

- Right-size requests from real usage. Requests that are too high waste nodes; too low
  and pods get throttled or evicted.
- Scale non-production clusters down at night.
- Use cheaper interruptible nodes for workloads that tolerate it, with PDBs and enough
  replicas.
