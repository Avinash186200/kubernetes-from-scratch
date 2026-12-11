.DEFAULT_GOAL := help
SHELL := bash

CLUSTER     ?= kfs
IMAGE       ?= kfs-app:dev
IMAGE_V2    ?= kfs-app:dev-v2
PYTHON      ?= python
KUBECONFORM ?= kubeconform
K8S_VERSION := $(shell sed -n 's/^KUBERNETES_VERSION=//p' scripts/versions.sh)
OVERLAYS    := k8s/base k8s/overlays/dev k8s/overlays/prod

.PHONY: help env cluster-up build load deploy test rollout-demo load-test cluster-down \
        all status backup restore unit lint validate check

help: ## Show this help
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-13s %s\n", $$1, $$2}'

env: ## Create k8s/base/.env from .env.example if it does not exist
	@test -f k8s/base/.env || { cp k8s/base/.env.example k8s/base/.env; echo "created k8s/base/.env; change POSTGRES_PASSWORD"; }

cluster-up: ## Create the kind cluster and install ingress-nginx + metrics-server
	bash scripts/cluster-up.sh

build: ## Build the app image
	docker build -t $(IMAGE) app

load: ## Copy the app image into the kind node (no registry needed)
	kind load docker-image $(IMAGE) --name $(CLUSTER)

deploy: env ## Apply the dev overlay and wait for the rollout
	bash scripts/deploy.sh

test: ## End-to-end checks against the running cluster
	bash scripts/smoke-test.sh

rollout-demo: ## Build v2, roll it out, roll out a broken image, roll back
	docker build --build-arg APP_VERSION=1.1.0 -t $(IMAGE_V2) app
	kind load docker-image $(IMAGE_V2) --name $(CLUSTER)
	NEW_IMAGE=$(IMAGE_V2) NEW_VERSION=1.1.0 bash scripts/rollout-demo.sh

load-test: ## Send CPU-heavy traffic and watch the HPA scale out
	PYTHON=$(PYTHON) bash scripts/load-test.sh

cluster-down: ## Delete the kind cluster
	bash scripts/cluster-down.sh

all: cluster-up build load deploy test ## cluster-up, build, load, deploy, test

status: ## Show what is running in the kfs namespace
	kubectl --context kind-$(CLUSTER) -n kfs get pods,svc,ingress,hpa,pdb,pvc,cronjob

backup: ## Run the backup CronJob now and print the dump file name
	bash scripts/backup.sh

restore: ## Restore FILE=app-<time>.dump from the backup volume (default: newest)
	bash scripts/restore.sh $(FILE)

unit: ## Run the Python tests (app, load generator, manifest rules)
	$(PYTHON) -m pytest -q

lint: ## ruff + yamllint
	$(PYTHON) -m ruff check .
	$(PYTHON) -m ruff format --check .
	$(PYTHON) -m yamllint -s .

validate: env ## kustomize build every overlay and validate it with kubeconform
	@for o in $(OVERLAYS); do \
	  echo "== $$o"; \
	  kubectl kustomize $$o | $(KUBECONFORM) -strict -summary -kubernetes-version $(K8S_VERSION) - || exit 1; \
	done

check: lint unit validate ## Every static check CI runs (no cluster needed)
