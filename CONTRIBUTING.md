# Contributing

1. Fork and branch from `main`.
2. Run the checks before you open a pull request:

   ```bash
   make check        # ruff, yamllint, pytest, kustomize build + kubeconform
   make all          # kind cluster, build, load, deploy, smoke test
   make rollout-demo # rolling update, broken rollout, rollback
   make load-test    # HPA scale-out
   make cluster-down
   ```

   In CI, the static job takes under a minute and the e2e job about 5 to 6 minutes (first run: 19 s and 5 min 24 s)
   (its timeout is 15). Locally, `make cluster-up` takes 1 to 3 minutes and the rest
   about 5 minutes on a laptop.

3. If you change a version, change it in `scripts/versions.sh` and the files it names.
   `tests/test_manifests.py` fails if they disagree.
4. Keep changes small and explain *why* in the PR description. If you add a manifest,
   add or update its page in `docs/`.
5. Never commit `.env` files, keys or real Secrets. `.gitignore` covers them, and CI
   and the tests fail if one is tracked.
