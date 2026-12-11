# Step 9. HorizontalPodAutoscaler

File: [`k8s/base/09-hpa.yaml`](../k8s/base/09-hpa.yaml)

## What

An HPA that keeps between 2 and 5 app pods. It aims for average CPU at 50% of the
**request** (100m), so 50m per pod.

```yaml
minReplicas: 2
maxReplicas: 5
metrics:
  - type: Resource
    resource: {name: cpu, target: {type: Utilization, averageUtilization: 50}}
behavior:
  scaleDown: {stabilizationWindowSeconds: 60}
```

## How it decides

About every 15 seconds the HPA reads pod CPU from metrics-server and computes:

```
desired = ceil(current replicas × current utilisation / target utilisation)
```

At 2 pods and 400% utilisation: `ceil(2 × 400 / 50) = 16`, capped at 5.

Scale-up is fast by default. Scale-down waits for the stabilisation window: the HPA
takes the highest recommendation of the last 60 s, so a short dip does not remove
pods that are needed a moment later. The Kubernetes default is 300 s. I use 60 s here
so the demo settles quickly. The prod overlay uses 300 s.

## Why

- **`minReplicas: 2`**: one pod is a single point of failure. Two also lets the PDB in
  step 10 allow a node drain.
- **Utilisation is relative to the request.** That is why step 5 needs requests. With
  no CPU request, the HPA cannot compute a percentage and shows `<unknown>`.
- **CPU fits this app.** The `/work` endpoint burns CPU on purpose. For an app that
  waits on I/O, CPU is a poor signal; scale on request rate or queue length instead
  (custom or external metrics).

## Run the load test

```bash
make load-test     # 8 threads, 120 s, GET /work?ms=100 through the Ingress
```

The load generator is [`app/src/kfsapp/loadgen.py`](../app/src/kfsapp/loadgen.py),
about 120 lines of standard-library Python. The script prints the HPA every 15 s.
One run on my laptop (the README's results table is from a different run, so the
numbers differ a little):

```
[ 15s] kfs-app   Deployment/kfs-app   cpu: <unknown>/50%   2     5     2
[ 31s] kfs-app   Deployment/kfs-app   cpu: 424%/50%   2     5     2
[ 46s] kfs-app   Deployment/kfs-app   cpu: 489%/50%   2     5     5
[ 61s] kfs-app   Deployment/kfs-app   cpu: 398%/50%   2     5     5
...
requests: 5275  errors: 0  elapsed: 120.1s  rate: 43.9/s
latency ms: p50 166  p95 303  max 548
distinct pods that answered: 5
```

`<unknown>` at the start is normal for fresh pods: metrics-server needs a scrape or
two before it has data. Utilisation stays above 400% even at 5 pods, because each
pod hits its 500m limit and the HPA is already at `maxReplicas`. The real cap on
throughput here is the laptop, not the HPA.

About a minute after the load stops, the HPA goes back to 2:

```bash
kubectl --context kind-kfs -n kfs describe hpa kfs-app | tail -4
#  Normal  SuccessfulRescale  New size: 5; reason: cpu resource utilization (percentage of request) above target
#  Normal  SuccessfulRescale  New size: 2; reason: All metrics below target
```

## What the HPA does not do

It adds pods, not nodes. When the nodes are full, new pods stay `Pending`. In a real
cluster, a node autoscaler (Cluster Autoscaler or Karpenter) adds nodes. See
[production.md](production.md).

Next: [Step 10. PodDisruptionBudget](10-pdb.md)
