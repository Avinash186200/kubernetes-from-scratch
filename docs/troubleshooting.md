# Troubleshooting

When something is wrong, I run the same four commands first, in this order:

```bash
kubectl --context kind-kfs -n kfs get pods -o wide            # what state is each pod in?
kubectl --context kind-kfs -n kfs describe pod <pod>          # the Events at the bottom say why
kubectl --context kind-kfs -n kfs logs <pod> --previous       # logs of the last crashed container
kubectl --context kind-kfs -n kfs get events --sort-by=.lastTimestamp | tail -20
```

`describe` answers most questions. Read the **Events** section at the bottom, and the
**Last State** of each container.

Below I leave out `--context kind-kfs` to keep the commands short. Add it, or run
`kubectl config use-context kind-kfs` once.

---

## CrashLoopBackOff

**What it means:** the container starts, exits, and Kubernetes restarts it with a
growing delay (10 s, 20 s, 40 s ... up to 5 minutes).

**Find out why:**

```bash
kubectl -n kfs logs <pod> --previous     # output of the run that crashed
kubectl -n kfs describe pod <pod>        # Last State: Terminated, Reason, Exit Code
```

| Exit code / reason | Usual cause |
|---|---|
| `Error`, exit 1 | the app raised an error at start. Read the log. Often a missing env var or a bad config value |
| `OOMKilled`, exit 137 | it used more memory than its limit. Raise the limit or fix the leak |
| exit 137 without OOM | killed by a failing liveness probe (see below) |
| `ContainerCannotRun`, exit 127/128 | wrong `command`, or the binary is not in the image |
| Read-only file system in the log | the app writes outside `/tmp`. Mount an `emptyDir` there |

---

## ImagePullBackOff / ErrImagePull

**What it means:** the node cannot get the image. Kubernetes retries with a delay.

```bash
kubectl -n kfs describe pod <pod> | grep -A3 -i failed
```

On kind, the cause is nearly always one of these:

- **You did not load the image.** kind nodes do not see your local Docker images. Run
  `make build load`. Check what the node has:
  `docker exec kfs-control-plane crictl images | grep kfs-app`
- **The tag in the manifest differs from the one you built.** The dev overlay uses
  `kfs-app:dev`. The base files (used by the one-step-at-a-time path) use
  `kfs-app:1.0.0`.
- **You used `:latest`.** For `latest`, the default pull policy is `Always`, so the node
  tries Docker Hub even though the image is loaded. Use a real tag.

On a real cluster: a typo in the name, a private registry without an
`imagePullSecret`, or a registry rate limit.

The rollout demo (step 8) causes this on purpose, to show that the old pods keep
serving.

---

## Pod stuck in Pending

```bash
kubectl -n kfs describe pod <pod> | tail -5
```

| Event message | Cause and fix |
|---|---|
| `0/1 nodes are available: 1 Insufficient cpu` | the requests do not fit. Lower requests, lower `maxReplicas`, or add nodes |
| `pod has unbound immediate PersistentVolumeClaims` | the PVC is not bound. See next section |
| `didn't match Pod's node affinity/selector` | a `nodeSelector` or affinity no node satisfies |
| `had untolerated taint` | the node has a taint the pod does not tolerate |

---

## PVC stuck in Pending

```bash
kubectl -n kfs get pvc
kubectl -n kfs describe pvc data-postgres-0
kubectl get storageclass
```

- **`WaitForFirstConsumer`** is normal. kind's `standard` class waits until a pod uses
  the claim, so the volume is created on the node where the pod runs. It binds as
  soon as the pod is scheduled.
- **`no persistent volumes available ... and no storage class is set`**: the cluster
  has no default StorageClass. Set `storageClassName` on the claim or mark a class as
  default.
- **Wrong access mode.** `ReadWriteMany` needs storage that supports it (NFS, a cloud
  file service). kind's local-path provisioner supports only `ReadWriteOnce`.
- **Resizing.** Changing the size in a StatefulSet's `volumeClaimTemplates` does not
  resize existing PVCs. Edit the PVC itself, and only if the StorageClass has
  `allowVolumeExpansion: true`.

---

## Probes failing

**Readiness failing** (`READY 0/1`, no restarts): the pod is out of the Service. For
this app, `/readyz` fails when Postgres does not answer.

```bash
kubectl -n kfs describe pod <app-pod> | grep -i -A2 readiness
kubectl -n kfs get pods -l app.kubernetes.io/name=postgres
kubectl -n kfs exec deploy/kfs-app -- python -c \
  "import urllib.request; print(urllib.request.urlopen('http://127.0.0.1:8000/readyz').read())"
```

**Liveness failing** (restarts going up, `Liveness probe failed` in Events): the
container is killed and restarted. Common causes:

- The liveness probe checks a dependency. Never let liveness check the database; that
  is what readiness is for.
- `timeoutSeconds` is too short for a busy pod. Under CPU throttling, a 1 s timeout
  fails easily.
- No startup probe, and the app starts slowly, so liveness kills it before it is up.

**Wrong port or path:** `connect: connection refused` means nothing listens on that
port; `HTTP probe failed with statuscode: 404` means a wrong path. Use named ports
(`port: http`) so the probe follows the container port.

---

## Other things I have hit

| Symptom | Cause |
|---|---|
| `violates PodSecurity "restricted:latest"` on create | the pod does not set `runAsNonRoot`, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]` or `seccompProfile`. The error lists which |
| HPA shows `cpu: <unknown>/50%` | metrics-server not ready yet (wait ~30 s), the pods are new, or the container has no CPU request |
| Ingress returns 404 | the `Host` header does not match the rule. Send `-H 'Host: kfs.localhost'` |
| Ingress returns 503 | the Service has no ready endpoints: `kubectl -n kfs get endpointslices` |
| `failed calling webhook "validate.nginx.ingress.kubernetes.io"` | the ingress-nginx controller is still starting. `scripts/deploy.sh` retries for this reason |
| a pod cannot resolve `postgres` after step 11 | egress is denied and DNS is not allowed. Check the `allow-dns` policy |
| app pods `Running` but the app cannot reach Postgres after step 11 | an allow is missing on one side. App to Postgres needs egress on the app **and** ingress on Postgres |
| `kubectl` acts on the wrong cluster | pass `--context kind-kfs`, as every script here does |
| port 8080 already in use on `make cluster-up` | change `hostPort` in `kind/cluster.yaml` and set `INGRESS_URL` for the scripts |
