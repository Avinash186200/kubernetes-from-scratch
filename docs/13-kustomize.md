# Step 13. Kustomize base and overlays

Files: [`k8s/base/kustomization.yaml`](../k8s/base/kustomization.yaml),
[`k8s/overlays/dev/`](../k8s/overlays/dev/), [`k8s/overlays/prod/`](../k8s/overlays/prod/)

## What

Steps 1 to 12 applied files one at a time. Kustomize turns them into one unit.

- **base**: lists the numbered files, sets `namespace: kfs`, adds the
  `app.kubernetes.io/part-of: kfs` label, and generates the Secret (step 3).
- **dev overlay**: uses the base as is, sets the image tag to `dev` (the image
  `make build` creates) and suspends the backup schedule. This is what `make deploy`
  and CI apply.
- **prod overlay**: the shape a real cluster would get. CI builds and validates it;
  nothing applies it.

| | dev | prod |
|---|---|---|
| namespace | `kfs` | `kfs-prod` |
| image | `kfs-app:dev` | `registry.example.com/kfs-app:1.0.0` |
| app requests / limits | 100m, 128Mi / 500m, 256Mi | 250m, 256Mi / 1 CPU, 512Mi |
| HPA | 2 to 5, scale-down window 60 s | 3 to 10, 300 s |
| PDB `minAvailable` | 1 | 2 |
| topology spread | none (one node) | across nodes and zones |
| Ingress | `kfs.localhost`, plain HTTP | `kfs.example.com` with TLS secret `kfs-tls` |
| Postgres and backup volumes | 1 GiB | 20 GiB |
| backup CronJob | suspended | 02:00 UTC |

## Why kustomize

- **No templates.** Every file is valid Kubernetes YAML on its own. You can read the
  base without learning a template language, and `kubectl` has kustomize built in
  (`kubectl apply -k`).
- **Overlays say only what differs.** The prod overlay is about 100 lines of patches,
  not a copy of every manifest. A copy drifts; a patch cannot.
- **Generators with hashes** roll pods when config or secrets change (step 3).

When does Helm fit better? When you ship a package that other people install with
their own values, or you need logic (loops, conditionals). For one team's own app,
I find kustomize simpler. I left a Helm chart out of this repo to keep it small.

## Run it

```bash
kubectl kustomize k8s/overlays/dev | less      # see exactly what will be applied
kubectl kustomize k8s/overlays/prod | less
diff <(kubectl kustomize k8s/overlays/dev) <(kubectl kustomize k8s/overlays/prod)
make deploy                                     # kubectl apply -k k8s/overlays/dev, then wait
make validate                                   # build each overlay and validate with kubeconform
```

`make validate` runs [kubeconform](https://github.com/yannh/kubeconform) in strict
mode against the Kubernetes 1.35.8 schemas. Strict mode rejects unknown fields, so a
typo like `readinesProbe` fails the build instead of being silently ignored by the
API server. CI runs it on every push.

```
== k8s/overlays/prod
Summary: 19 resources found parsing stdin - Valid: 19, Invalid: 0, Errors: 0, Skipped: 0
```

## Tests on the manifests

kubeconform checks each object against the schema. It cannot check that objects agree
with each other. [`tests/test_manifests.py`](../tests/test_manifests.py) does that:
the Service selector matches the pod labels, the HPA targets the right Deployment, the
PDB leaves room to drain, every container has requests, limits and a locked-down
security context, no Secret is committed, and the pinned versions agree across files.

Next: [Troubleshooting](troubleshooting.md), then [What production adds](production.md)
