# Step 10. PodDisruptionBudget

File: [`k8s/base/10-pdb.yaml`](../k8s/base/10-pdb.yaml)

## What

```yaml
minAvailable: 1
selector:
  matchLabels: {app.kubernetes.io/name: kfs-app}
```

At least one app pod must stay up during a **voluntary** disruption.

## Why

Some disruptions are planned: `kubectl drain` before node maintenance, a cluster
upgrade, the node autoscaler removing an empty node. They all evict pods through
the Eviction API, and the Eviction API respects PDBs. Without a PDB, a drain can evict
every replica of your app at the same moment.

What a PDB does **not** cover: a node crash, an OOM kill, or someone running
`kubectl delete pod`. Those are not evictions. Replicas spread across nodes are the
protection there (see the prod overlay's `topologySpreadConstraints`).

## Choosing the number

- `minAvailable` must be **lower** than the number of replicas, or no pod can ever be
  evicted and drains hang. With the HPA's minimum of 2 and `minAvailable: 1`, one pod
  can always move. A test checks this rule.
- The prod overlay uses `minAvailable: 2` with `minReplicas: 3`.
- No PDB for the single Postgres pod. See step 4 for why.

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/10-pdb.yaml
kubectl --context kind-kfs -n kfs get pdb
# NAME      MIN AVAILABLE   MAX UNAVAILABLE   ALLOWED DISRUPTIONS
# kfs-app   1               N/A               1
```

`ALLOWED DISRUPTIONS` is how many pods may be evicted right now. With 2 ready pods,
it is 1. With only one pod it would be 0, but the HPA keeps at least 2, so to see
that you have to remove the HPA first:

```bash
kubectl --context kind-kfs -n kfs delete hpa kfs-app
kubectl --context kind-kfs -n kfs scale deployment/kfs-app --replicas=1
kubectl --context kind-kfs -n kfs get pdb kfs-app -o jsonpath='{.status.disruptionsAllowed}{"\n"}'
# 0
make deploy     # puts the HPA back; it scales to 2 again
```

On a one-node kind cluster I cannot show a real drain (the pods have nowhere to go).
A multi-node kind config is on the [roadmap](../ROADMAP.md).

Next: [Step 11. NetworkPolicy](11-networkpolicy.md)
