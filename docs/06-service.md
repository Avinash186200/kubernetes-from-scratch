# Step 6. Service

File: [`k8s/base/06-service.yaml`](../k8s/base/06-service.yaml)

## What

A `ClusterIP` Service `kfs-app`. Port 80 on the Service forwards to the container
port named `http` (8000) on every pod with the label
`app.kubernetes.io/name: kfs-app`.

## Why

Pods come and go, and each new pod gets a new IP. A Service gives them one stable
virtual IP and one DNS name, `kfs-app.kfs.svc.cluster.local` (or just `kfs-app`
inside the namespace).

Two details matter:

- **The selector is the contract.** The Service finds pods by label, not by name. If
  the label in the Deployment's pod template and the selector here drift apart, the
  Service has no endpoints and every request fails. A test in
  [`tests/test_manifests.py`](../tests/test_manifests.py) checks they match.
- **Only ready pods are endpoints.** This is where the readiness probe from step 5
  takes effect.

I use a named `targetPort: http`, not `8000`. If the container port changes, only the
Deployment changes.

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/06-service.yaml
kubectl --context kind-kfs -n kfs get endpointslices -l kubernetes.io/service-name=kfs-app
kubectl --context kind-kfs -n kfs port-forward svc/kfs-app 8000:80
# in another terminal:
curl -s http://127.0.0.1:8000/
```

`port-forward` is the quickest way to reach a Service from your laptop. It is a
debugging tool, not a way to serve users. For that, use an Ingress.

Next: [Step 7. Ingress](07-ingress.md)
