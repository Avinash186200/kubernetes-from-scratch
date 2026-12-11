# Step 0. Set up a local cluster

This guide continues
[docker-compose-production-stack](https://github.com/Avinash186200/docker-compose-production-stack),
which runs the same kind of app with Docker Compose on one host.

**What:** a one-node Kubernetes cluster on your laptop, with an Ingress controller
and metrics-server. **Why:** everything in this guide runs locally. No cloud
account, no bill, no real credentials.

## Tools

| Tool | Version I pin | Why |
|---|---|---|
| Docker | any recent | kind runs each Kubernetes node as a container |
| [kind](https://kind.sigs.k8s.io/) | v0.33.0 | creates the cluster |
| kubectl | 1.35.x (bundles kustomize) | talks to the cluster |
| make, bash, curl | any | the Makefile and scripts. On Windows, use Git Bash or WSL |
| Python | 3.11+ | unit tests and the load generator |
| kubeconform | v0.8.0 | optional; schema checks in `make validate` |

The exact versions live in [`scripts/versions.sh`](../scripts/versions.sh). On
Linux (amd64), `scripts/install-tools.sh` downloads kind, kubectl and kubeconform
into `./bin` and checks each SHA-256. CI uses the same script. On macOS or
Windows, use your package manager (`brew install kind kubectl`,
`winget install Kubernetes.kind Kubernetes.kubectl`) or the release pages.

## Create the cluster

```bash
make cluster-up
```

This runs [`scripts/cluster-up.sh`](../scripts/cluster-up.sh). It does three things:

1. `kind create cluster --config kind/cluster.yaml`. The config in
   [`kind/cluster.yaml`](../kind/cluster.yaml) pins the node image by digest
   (Kubernetes 1.35.8). It labels the node `ingress-ready=true` and maps host port
   **8080** (on 127.0.0.1 only) to port 80 on the node.
2. `kubectl apply -k kind/addons`. That installs ingress-nginx and metrics-server
   from pinned upstream URLs. A kustomize patch adds `--kubelet-insecure-tls` to
   metrics-server, because kind's kubelets use self-signed certificates.
3. It waits until both controllers are rolled out.

Check it:

```bash
kubectl --context kind-kfs get nodes
kubectl --context kind-kfs -n ingress-nginx get pods
kubectl --context kind-kfs top nodes     # works once metrics-server has data (~30 s)
```

## Why I always pass `--context`

Every script calls `kubectl --context kind-kfs ...`. If your kubeconfig also holds a
work cluster, a script can never touch it by mistake. I recommend the same habit
by hand.

## Build the image and load it

```bash
make build    # docker build -t kfs-app:dev app
make load     # kind load docker-image kfs-app:dev --name kfs
```

kind nodes cannot see your local Docker images. `kind load` copies the image into
the node, so no registry is needed. Because the tag is not `latest`,
`imagePullPolicy: IfNotPresent` uses the loaded copy and never tries to pull.

The [Dockerfile](../app/Dockerfile) has two stages. The first installs the
dependencies into a virtualenv. The second copies only that virtualenv and the source
into a clean slim image, and runs as uid 10001. The result is 65.7 MB compressed
(the content size `docker image ls` shows with the containerd image store) and
275 MB unpacked on disk.

## Two ways through this guide

- **Fast:** `make deploy` applies everything at once through the dev overlay. Then read
  each step to see why it is there.
- **One step at a time:** apply each numbered file by hand, as each page shows. The
  manual commands use the image tag in the base manifests, so build and load that tag
  once:

  ```bash
  make build load IMAGE=kfs-app:1.0.0
  ```

## minikube instead of kind

It works, with three changes:

- `minikube start --kubernetes-version=v1.35.8`
- `minikube addons enable ingress` and `minikube addons enable metrics-server`
  instead of `kind/addons`.
- `minikube image load kfs-app:dev` instead of `kind load`. For the Ingress, use
  `minikube tunnel` or `curl -H 'Host: kfs.localhost' http://$(minikube ip)/`.

The Make targets assume kind. The manifests do not care.

## Clean up

```bash
make cluster-down   # deletes the cluster, including the Postgres volume
```

Next: [Step 1. Namespace](01-namespace.md)
