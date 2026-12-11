# Step 11. NetworkPolicy

File: [`k8s/base/11-networkpolicy.yaml`](../k8s/base/11-networkpolicy.yaml)

## What

Six small policies:

| Policy | Selects | Allows |
|---|---|---|
| `default-deny-all` | every pod | nothing, in or out |
| `allow-dns` | every pod | out to CoreDNS in `kube-system`, port 53 |
| `app-from-ingress` | app | in from the ingress-nginx controller pods only, port 8000 |
| `app-to-postgres` | app | out to Postgres, port 5432 |
| `backup-to-postgres` | backup job | out to Postgres, port 5432 |
| `postgres-from-app-and-backup` | Postgres | in from app and backup pods, port 5432 |

## Why

By default every pod can talk to every other pod in the cluster. If one pod is
compromised, it can reach the database directly. Default-deny plus explicit allows
turns the picture in the table above into the only paths that exist.

How the rules combine:

- Policies are **additive**. A pod selected by any policy is denied everything not
  allowed by some policy. There is no "deny" rule to write, only allows.
- Ingress and egress are separate. App to Postgres needs **both** an egress allow on
  the app and an ingress allow on Postgres.
- **DNS first.** With egress denied, a pod cannot even resolve `postgres`. Forgetting
  `allow-dns` is the classic mistake; the symptom is name lookup timeouts.
- Namespaces are matched by the `kubernetes.io/metadata.name` label, which Kubernetes
  sets on every namespace automatically.
- Probes from the kubelet are not blocked: traffic from a pod's own node is always
  allowed.

## Does kind enforce it?

A NetworkPolicy is only an object. The network plugin (CNI) must enforce it. kind's
default CNI, kindnet, does in the version pinned here. The smoke test checks it
rather than assuming it.

It starts a pod labelled `np-probe` and tries to open a TCP connection to Postgres.
On its own, that pod is already blocked by `default-deny-all` (it has no egress at
all), which would hide whether Postgres's own rule works. So the test first adds a
test-only policy, `test-np-probe-egress`, that lets `np-probe` send to Postgres on
5432. After that, the only thing that can stop the connection is
`postgres-from-app-and-backup`. The test removes both the pod and its policy at the end.

```
== NetworkPolicy: Postgres refuses a pod that is not the app or the backup
pod/np-probe created
blocked: TimeoutError
```

I checked that the test can fail: with `postgres-from-app-and-backup` changed to
`ingress: [{}]` (allow everything), the probe connects and `make test` fails.

DNS still works for the probe (it resolves `postgres`). If DNS fails, the probe exits
with a different code, so a broken DNS rule cannot pass as "blocked".

What the smoke test covers, and what it does not:

| Rule | Covered by |
|---|---|
| `postgres-from-app-and-backup` refuses other pods | the probe above |
| `allow-dns` | the probe resolves `postgres` |
| `app-from-ingress` lets the controller in | every request through the Ingress |
| `app-to-postgres` lets the app out | `/readyz` and the note writes |
| `backup-to-postgres` lets the backup out | the backup and restore round trip |
| `default-deny-all` on egress | not tested on its own (the probe's egress is opened on purpose) |
| `app-from-ingress` refuses pods other than the controller | not tested |

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/11-networkpolicy.yaml
kubectl --context kind-kfs -n kfs get networkpolicy
make test     # includes the probe above
```

Next: [Step 12. Backup CronJob](12-backup.md)
