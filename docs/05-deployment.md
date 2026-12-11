# Step 5. Deployment: resources, probes, security

File: [`k8s/base/05-deployment.yaml`](../k8s/base/05-deployment.yaml)

## What

A Deployment `kfs-app` that runs the notes API. It is the biggest file in the guide,
because most of what makes a pod well-behaved lives here.

## Resources

```yaml
requests: {cpu: 100m, memory: 128Mi}
limits:   {cpu: 500m, memory: 256Mi}
```

- **Requests** are what the scheduler reserves. A pod only lands on a node with that
  much free. The HPA (step 9) also measures CPU as a percentage of the request.
- **Limits** are the ceiling. Over the CPU limit, the container is throttled. Over the
  memory limit, it is killed (`OOMKilled`).

I always set both. Without requests, the scheduler packs pods blindly. Without a
memory limit, one leaking pod can starve the whole node.

## Three probes

| Probe | Endpoint | Question it answers | On failure |
|---|---|---|---|
| startup | `/healthz` | has the process started yet? | keeps waiting, up to 30 × 2 s; then restart |
| liveness | `/healthz` | is the process stuck? | restart the container |
| readiness | `/readyz` | should it get traffic now? | removed from the Service, not restarted |

The important rule: **liveness never checks the database.** If it did, a short
Postgres outage would fail every app pod's liveness probe, and Kubernetes would
restart all of them, for no gain. Readiness checks the database. When Postgres is
down, the pods leave the Service and come back by themselves when it returns.

The startup probe holds the other two off until the app is up. Without it, a slow
start can fail liveness and cause a restart loop.

## Security context

```yaml
securityContext:                 # pod level
  runAsNonRoot: true
  runAsUser: 10001
  seccompProfile: {type: RuntimeDefault}
containers[].securityContext:     # container level
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities: {drop: ["ALL"]}
```

This meets the namespace's `restricted` rule. The root filesystem is mounted
read-only, so an attacker cannot drop a file into the image. The smoke test checks the
mount itself (the `/` line in `/proc/mounts` must say `ro`). A test that only tries to
write a file would prove nothing here: the app runs as uid 10001, so writing to a
root-owned folder fails even on a writable filesystem. `/tmp` is a small `emptyDir` for
anything that needs scratch space. `automountServiceAccountToken: false`, because the
app never calls the Kubernetes API.

## Graceful shutdown

`preStop: sleep: 5` waits 5 seconds before the container gets `SIGTERM`. During those
seconds the pod has already left the Service, and ingress-nginx stops sending it
requests. Without the pause, a few requests can hit a pod that is shutting down. The
rollout demo in step 8 counts failed requests, and the count is zero.

(The built-in `sleep` action needs a recent Kubernetes. On an old cluster, use
`exec: {command: ["sleep", "5"]}`.)

## No `replicas` field

The HPA in step 9 owns the replica count. If the Deployment also set `replicas`, every
`kubectl apply` would reset it and fight the HPA. Until step 9, Kubernetes runs one
pod.

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/05-deployment.yaml
kubectl --context kind-kfs -n kfs rollout status deployment/kfs-app
kubectl --context kind-kfs -n kfs get pods -l app.kubernetes.io/name=kfs-app
kubectl --context kind-kfs -n kfs exec deploy/kfs-app -- id
# uid=10001(app) gid=10001(app) groups=10001(app)
```

Watch readiness react to the database:

```bash
kubectl --context kind-kfs -n kfs scale statefulset/postgres --replicas=0
kubectl --context kind-kfs -n kfs get pods -w      # app pods go 0/1 READY, RESTARTS stays 0
kubectl --context kind-kfs -n kfs scale statefulset/postgres --replicas=1   # back to 1/1
```

Next: [Step 6. Service](06-service.md)
