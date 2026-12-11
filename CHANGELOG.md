# Changelog

## 1.0.0 - 2026-12-11

- FastAPI notes service with liveness (`/healthz`), readiness (`/readyz`) and a
  CPU-burn endpoint (`/work`) for autoscaling demos. Multi-stage, non-root image.
- Twelve numbered manifests: Namespace with Pod Security `restricted`, ConfigMap,
  generated Secret, Postgres StatefulSet with a PVC, Deployment with requests, limits,
  startup / liveness / readiness probes and a zero-downtime rolling update, Service,
  Ingress (ingress-nginx), HorizontalPodAutoscaler, PodDisruptionBudget, default-deny
  NetworkPolicy with explicit allows, and a backup CronJob.
- Kustomize base with dev and prod overlays.
- kind cluster config and add-ons (ingress-nginx, metrics-server) at pinned versions.
- Make targets: cluster-up, build, load, deploy, test, rollout-demo, load-test,
  backup, restore, cluster-down, and static checks.
- Smoke test (Ingress, hardening, HPA metrics, NetworkPolicy, backup and restore),
  rollout demo that counts failed requests, and a standard-library load generator.
- A docs page per step, plus troubleshooting and "what production adds".
- CI: static checks (ruff, yamllint, pytest, kubeconform, shellcheck, hadolint) and an
  end-to-end job on a kind cluster.
