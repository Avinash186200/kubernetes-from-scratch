# Step 7. Ingress

File: [`k8s/base/07-ingress.yaml`](../k8s/base/07-ingress.yaml)

## What

An Ingress that sends HTTP requests for host `kfs.localhost` to the `kfs-app` Service.
ingress-nginx, installed by `make cluster-up`, does the actual routing.

On kind, the path of a request is:

```
curl 127.0.0.1:8080  ->  kind node port 80  ->  ingress-nginx pod  ->  app pod
```

## Why

A Service of type `ClusterIP` is only reachable inside the cluster. An Ingress is
the standard way to expose HTTP: one entry point, routing by host name and path, and
TLS in one place. One controller can serve many apps.

- `ingressClassName: nginx` says which controller owns this Ingress. A cluster can run
  more than one.
- Routing is by `Host` header. `curl` and browsers resolve `*.localhost` to
  127.0.0.1, so `http://kfs.localhost:8080/` works in a browser. The scripts send the
  header explicitly, so they work everywhere.
- ingress-nginx sends traffic straight to pod IPs from the Service's endpoints. It
  does not go through the Service's virtual IP. The readiness rule still applies.

## Run it

```bash
kubectl --context kind-kfs -n kfs apply -f k8s/base/07-ingress.yaml
kubectl --context kind-kfs -n kfs get ingress
curl -s -H 'Host: kfs.localhost' http://127.0.0.1:8080/
# {"service":"kfsapp","version":"1.0.0","pod":"kfs-app-..."}
curl -s -H 'Host: kfs.localhost' -X POST -H 'content-type: application/json' \
  -d '{"text":"hello"}' http://127.0.0.1:8080/notes
curl -s -H 'Host: kfs.localhost' http://127.0.0.1:8080/notes
```

A different host gets nginx's 404, because no rule matches:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: other.localhost' http://127.0.0.1:8080/
# 404
```

## A note on ingress-nginx

The ingress-nginx project was retired in March 2026. Its last release (v1.15.1,
pinned here) still works, but it gets no more fixes, including security fixes. I
keep it in this guide because the `Ingress` API itself is stable and is what most
existing clusters use, so it is still worth knowing. For a new cluster, I would pick
a [Gateway API](https://gateway-api.sigs.k8s.io/) implementation. A Gateway API
version of this step is on the [roadmap](../ROADMAP.md).

Next: [Step 8. Rolling update and rollback](08-rolling-update.md)
