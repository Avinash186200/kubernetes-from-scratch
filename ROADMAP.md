# Roadmap

Done in 1.0.0: see [CHANGELOG.md](CHANGELOG.md).

## Next

- **Gateway API version of step 7.** ingress-nginx was retired in March 2026. Add an
  `HTTPRoute` with a maintained Gateway API implementation, and keep the Ingress page
  for people who meet it on existing clusters.
- **Multi-node kind config** (one control plane, three workers) so step 10 can show a
  real `kubectl drain` held back by the PodDisruptionBudget, and the topology spread
  from the prod overlay has somewhere to spread.
- **Off-cluster backups.** Copy each dump to an S3-compatible bucket, tested against a
  local MinIO pod (no cloud credentials), and a scheduled restore test.
- **Secrets without a `.env` file.** A Sealed Secrets or SOPS walkthrough, so the
  encrypted Secret can live in git.
- **Image digests and scanning.** Pin the app image by digest in the prod overlay; scan
  it in CI.
- **A minimal Helm chart** next to the kustomize overlays, to compare the two honestly.
- **Metrics and dashboards.** Expose app metrics and scrape them, feeding the
  observability-starter repo.

## Later

- GitOps: an Argo CD or Flux walkthrough that applies the dev overlay from git.
- A canary rollout with progressive delivery, compared with the plain rolling update.
- Postgres through an operator, with a replica and failover.
