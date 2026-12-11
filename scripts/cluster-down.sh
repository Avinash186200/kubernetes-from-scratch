#!/usr/bin/env bash
# Delete the kind cluster and everything in it (including the Postgres volume).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib.sh
kind delete cluster --name "$CLUSTER_NAME"
