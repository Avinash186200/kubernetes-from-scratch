# Pinned tool and add-on versions. Sourced by the scripts and by CI.
# kind/cluster.yaml (node image) and kind/addons/kustomization.yaml (URLs)
# must match these; tests/test_manifests.py checks that they do.
# shellcheck shell=bash disable=SC2034
KIND_VERSION=v0.33.0
KUBERNETES_VERSION=1.35.8
KUBECONFORM_VERSION=v0.8.0
INGRESS_NGINX_VERSION=controller-v1.15.1
METRICS_SERVER_VERSION=v0.9.1

# SHA-256 of the linux-amd64 downloads, checked by scripts/install-tools.sh.
KIND_SHA256=aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d
KUBECTL_SHA256=874d5e72dbb819f43cff16bcd1e4f8bac5b7f2361fe1e55049b0a6c676fb0cbf
KUBECONFORM_SHA256=9bc2bffbf71f261128533edaf912153948b7ff238f9a531ae6d34466ec287883
