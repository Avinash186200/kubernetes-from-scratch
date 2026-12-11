# Step 8. Rolling update and rollback

Config: the `strategy` block in [`k8s/base/05-deployment.yaml`](../k8s/base/05-deployment.yaml).
Demo: [`scripts/rollout-demo.sh`](../scripts/rollout-demo.sh)

## What

```yaml
strategy:
  type: RollingUpdate
  rollingUpdate:
    maxSurge: 1         # one extra pod during the update
    maxUnavailable: 0   # never fewer ready pods than before
```

When the pod template changes (a new image, a new env var), Kubernetes creates a new
ReplicaSet. It starts one new pod, waits until it is **ready**, then stops one old
pod, and repeats.

## Why these numbers

`maxUnavailable: 0` means capacity never drops during a deploy. It also means that a
broken version cannot take the app down: if the new pod never becomes ready, the
rollout just stops, and the old pods keep serving. This is where the readiness probe
from step 5 pays off. Without it, "running" would count as "ready", and a broken
version would replace the good one.

The cost is one extra pod's worth of room on the cluster during a deploy.

## Run the demo

```bash
make rollout-demo
```

It builds `kfs-app:dev-v2` (same code, `APP_VERSION=1.1.0`), loads it into kind and
runs the script. A background loop calls the app through the Ingress the whole time,
pausing 0.2 s between requests (about 3 requests a second in my runs), and counts
every response that is not 200. Then:

1. **Update** to v2: `kubectl set image ...`, then `kubectl rollout status`. The app
   now reports 1.1.0.
2. **Broken update**: set an image that does not exist. The new pod sits in
   `ImagePullBackOff`. `rollout status` times out. Both old pods are still `Running`,
   and the app still answers with 1.1.0.
3. **Roll back**: `kubectl rollout undo` returns to the previous ReplicaSet (v2).
4. **Back to git**: `kubectl apply -k k8s/overlays/dev` puts the declared image back.

One run on my laptop, trimmed (the README's results table is from a different run):

```
== 3. roll out a broken image (kfs-app:does-not-exist): the rollout should stall
error: timed out waiting for the condition
NAME                       READY   STATUS             RESTARTS   AGE
kfs-app-7658768c69-tvszp   0/1     ImagePullBackOff   0          46s
kfs-app-fc75fd56b-sxztg    1/1     Running            0          49s
kfs-app-fc75fd56b-znvg5    1/1     Running            0          52s
maxUnavailable is 0, so the old pods still serve. version: 1.1.0
...
background requests so far: 212, failed: 0
ROLLOUT DEMO OK: no failed requests during two rollouts and a rollback
```

## Useful commands

```bash
kubectl --context kind-kfs -n kfs rollout history deployment/kfs-app
kubectl --context kind-kfs -n kfs rollout undo deployment/kfs-app                  # previous revision
kubectl --context kind-kfs -n kfs rollout undo deployment/kfs-app --to-revision=2
kubectl --context kind-kfs -n kfs rollout restart deployment/kfs-app               # same image, new pods
kubectl --context kind-kfs -n kfs rollout pause deployment/kfs-app                 # batch several changes
```

The script sets the `kubernetes.io/change-cause` annotation after each change, so
`rollout history` says why each revision exists.

## Rollback in real life

`kubectl rollout undo` is the fastest fix at 3 a.m. But it does not update the
`kubectl.kubernetes.io/last-applied-configuration` annotation that `kubectl apply`
uses, so the cluster no longer matches git. (In my runs, kubectl 1.36 printed a
warning saying so; do not count on every version doing that.) The lasting fix is to revert the change in git and let
the pipeline (or GitOps controller) apply it. That is why the demo ends with step 4.

Next: [Step 9. HorizontalPodAutoscaler](09-hpa.md)
