#!/usr/bin/env bash
# Install kind, kubectl and kubeconform for linux-amd64 into ./bin, at the
# versions in scripts/versions.sh, and verify each download's SHA-256.
# CI uses this. On a laptop you can use it too, or your package manager.
#   scripts/install-tools.sh && export PATH="$PWD/bin:$PATH"
#   TOOLS="kubectl kubeconform" scripts/install-tools.sh   # only some of them
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/versions.sh

[[ "$(uname -s)-$(uname -m)" == "Linux-x86_64" ]] || {
  echo "this script is for linux-amd64; see docs/00-setup.md for other systems" >&2
  exit 1
}
mkdir -p bin
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fetch() { # url sha256 dest
  curl -fsSL --retry 3 -o "$tmp/dl" "$1"
  echo "$2  $tmp/dl" | sha256sum -c --quiet - || { echo "checksum mismatch: $1" >&2; exit 1; }
  mv "$tmp/dl" "$3"
}

for tool in ${TOOLS:-kind kubectl kubeconform}; do
  case "$tool" in
    kind)
      fetch "https://github.com/kubernetes-sigs/kind/releases/download/${KIND_VERSION}/kind-linux-amd64" \
        "$KIND_SHA256" bin/kind
      chmod +x bin/kind
      bin/kind version
      ;;
    kubectl)
      fetch "https://dl.k8s.io/release/v${KUBERNETES_VERSION}/bin/linux/amd64/kubectl" \
        "$KUBECTL_SHA256" bin/kubectl
      chmod +x bin/kubectl
      bin/kubectl version --client
      ;;
    kubeconform)
      fetch "https://github.com/yannh/kubeconform/releases/download/${KUBECONFORM_VERSION}/kubeconform-linux-amd64.tar.gz" \
        "$KUBECONFORM_SHA256" "$tmp/kc.tgz"
      tar -xzf "$tmp/kc.tgz" -C bin kubeconform
      bin/kubeconform -v
      ;;
    *) echo "unknown tool: $tool (choose from kind, kubectl, kubeconform)" >&2; exit 1 ;;
  esac
done
