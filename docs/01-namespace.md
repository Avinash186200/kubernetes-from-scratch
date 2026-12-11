# Step 1. Namespace

File: [`k8s/base/01-namespace.yaml`](../k8s/base/01-namespace.yaml)

## What

A namespace called `kfs`. Everything in this guide goes in it.

## Why

- **One place to look.** `kubectl -n kfs get all` shows only this app.
- **One thing to delete.** `kubectl delete namespace kfs` removes it all.
- **A boundary for rules.** NetworkPolicy (step 11), resource quotas and RBAC all
  work per namespace.

The namespace also carries three labels:

```yaml
pod-security.kubernetes.io/enforce: restricted
pod-security.kubernetes.io/enforce-version: v1.35
pod-security.kubernetes.io/warn: restricted
```

These turn on Pod Security Admission, which is built into Kubernetes. The API server
now **rejects** any pod in `kfs` that is not "restricted": it must run as non-root,
drop all Linux capabilities, block privilege escalation and use the default seccomp
profile. I set this on day one, because it is much harder to add later, when ten
workloads already break the rules.

`enforce-version: v1.35` pins the rule set to the one Kubernetes 1.35 defines. With
`latest`, a cluster upgrade could tighten the rules and start rejecting pods with no
change on my side. I move the pin on purpose, when I upgrade.

## Run it

```bash
kubectl --context kind-kfs apply -f k8s/base/01-namespace.yaml
kubectl --context kind-kfs get namespace kfs --show-labels
```

Try to break the rule. This pod asks for root, so it is refused:

```bash
kubectl --context kind-kfs -n kfs run root-test --image=busybox:1.37 --restart=Never \
  --overrides='{"spec":{"securityContext":{"runAsUser":0}}}' -- id
# Error from server (Forbidden): pods "root-test" is forbidden: violates PodSecurity "restricted:v1.35" ...
```

Next: [Step 2. ConfigMap](02-configmap.md)
