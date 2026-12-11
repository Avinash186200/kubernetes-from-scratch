"""Rules every manifest in k8s/base must follow.

kubeconform checks that each object matches the Kubernetes schema. These tests
check the things a schema cannot: that names and labels line up across objects,
and that every container is locked down and has resource limits.
"""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "k8s" / "base"


def _load(path: Path) -> list[dict]:
    with path.open(encoding="utf-8") as fh:
        return [d for d in yaml.safe_load_all(fh) if d]


def _objects() -> list[dict]:
    return [obj for f in sorted(BASE.glob("[0-9][0-9]-*.yaml")) for obj in _load(f)]


OBJECTS = _objects()


def _one(kind: str, name: str) -> dict:
    found = [o for o in OBJECTS if o["kind"] == kind and o["metadata"]["name"] == name]
    assert len(found) == 1, f"expected one {kind}/{name}, found {len(found)}"
    return found[0]


def _pod_specs() -> list[tuple[str, dict]]:
    out = []
    for o in OBJECTS:
        name = f"{o['kind']}/{o['metadata']['name']}"
        if o["kind"] in ("Deployment", "StatefulSet"):
            out.append((name, o["spec"]["template"]))
        elif o["kind"] == "CronJob":
            out.append((name, o["spec"]["jobTemplate"]["spec"]["template"]))
    return out


POD_SPECS = _pod_specs()


def _versions() -> dict[str, str]:
    text = (ROOT / "scripts" / "versions.sh").read_text(encoding="utf-8")
    return dict(re.findall(r"^([A-Z_]+)=(\S+)$", text, flags=re.M))


def test_kustomization_lists_every_numbered_file():
    kust = _load(BASE / "kustomization.yaml")[0]
    numbered = sorted(p.name for p in BASE.glob("[0-9][0-9]-*.yaml"))
    assert kust["resources"] == numbered


def test_workloads_found():
    assert {n for n, _ in POD_SPECS} == {
        "Deployment/kfs-app",
        "StatefulSet/postgres",
        "CronJob/db-backup",
    }


@pytest.mark.parametrize(("name", "template"), POD_SPECS, ids=[n for n, _ in POD_SPECS])
def test_pod_meets_restricted_pod_security(name, template):
    spec = template["spec"]
    psc = spec["securityContext"]
    assert psc["runAsNonRoot"] is True
    assert isinstance(psc["runAsUser"], int) and psc["runAsUser"] > 0
    assert psc["seccompProfile"]["type"] == "RuntimeDefault"
    assert spec.get("automountServiceAccountToken") is False
    for c in spec["containers"]:
        sc = c["securityContext"]
        assert sc["allowPrivilegeEscalation"] is False, c["name"]
        assert sc["capabilities"]["drop"] == ["ALL"], c["name"]


@pytest.mark.parametrize(("name", "template"), POD_SPECS, ids=[n for n, _ in POD_SPECS])
def test_containers_have_requests_limits_and_pinned_images(name, template):
    for c in template["spec"]["containers"]:
        res = c["resources"]
        for section in ("requests", "limits"):
            assert {"cpu", "memory"} <= set(res[section]), f"{name} {section}"
        image = c["image"]
        assert ":" in image and not image.endswith(":latest"), image


def test_app_has_all_three_probes_and_liveness_skips_the_database():
    c = _one("Deployment", "kfs-app")["spec"]["template"]["spec"]["containers"][0]
    port_names = {p["name"] for p in c["ports"]}
    for probe in ("startupProbe", "livenessProbe", "readinessProbe"):
        assert c[probe]["httpGet"]["port"] in port_names
    assert c["livenessProbe"]["httpGet"]["path"] == "/healthz"
    assert c["readinessProbe"]["httpGet"]["path"] == "/readyz"
    assert c["securityContext"]["readOnlyRootFilesystem"] is True


def test_rolling_update_never_drops_ready_pods():
    dep = _one("Deployment", "kfs-app")["spec"]
    assert dep["strategy"]["type"] == "RollingUpdate"
    assert dep["strategy"]["rollingUpdate"]["maxUnavailable"] == 0
    assert "replicas" not in dep, "the HPA owns replicas; do not set it in the Deployment"


def test_service_selects_app_pods_and_ingress_targets_service():
    labels = _one("Deployment", "kfs-app")["spec"]["template"]["metadata"]["labels"]
    svc = _one("Service", "kfs-app")["spec"]
    assert svc["selector"].items() <= labels.items()
    backend = _one("Ingress", "kfs-app")["spec"]["rules"][0]["http"]["paths"][0]["backend"]
    assert backend["service"]["name"] == "kfs-app"
    assert backend["service"]["port"]["name"] in {p["name"] for p in svc["ports"]}


def test_app_finds_postgres_through_the_configmap():
    cm = _one("ConfigMap", "app-config")["data"]
    pg_svc = _one("Service", "postgres")["spec"]
    assert cm["POSTGRES_HOST"] == "postgres"
    assert int(cm["POSTGRES_PORT"]) == pg_svc["ports"][0]["port"]
    assert _one("StatefulSet", "postgres")["spec"]["serviceName"] == "postgres"


def test_hpa_and_pdb_point_at_the_app():
    hpa = _one("HorizontalPodAutoscaler", "kfs-app")["spec"]
    assert hpa["scaleTargetRef"] == {
        "apiVersion": "apps/v1",
        "kind": "Deployment",
        "name": "kfs-app",
    }
    assert 1 < hpa["minReplicas"] <= hpa["maxReplicas"]
    labels = _one("Deployment", "kfs-app")["spec"]["template"]["metadata"]["labels"]
    pdb = _one("PodDisruptionBudget", "kfs-app")["spec"]
    assert pdb["selector"]["matchLabels"].items() <= labels.items()
    assert pdb["minAvailable"] < hpa["minReplicas"], "PDB must leave room to drain a node"


def test_network_policy_denies_by_default_and_selects_real_pods():
    deny = _one("NetworkPolicy", "default-deny-all")["spec"]
    assert deny["podSelector"] == {}
    assert sorted(deny["policyTypes"]) == ["Egress", "Ingress"]
    pod_names = {t["metadata"]["labels"]["app.kubernetes.io/name"] for _, t in POD_SPECS}
    for np in (o for o in OBJECTS if o["kind"] == "NetworkPolicy"):
        sel = np["spec"]["podSelector"].get("matchLabels", {})
        if sel:
            assert sel["app.kubernetes.io/name"] in pod_names, np["metadata"]["name"]


def test_namespace_enforces_restricted_pod_security():
    ns = _one("Namespace", "kfs")
    assert ns["metadata"]["labels"]["pod-security.kubernetes.io/enforce"] == "restricted"


@pytest.mark.skipif(not (ROOT / ".git").exists(), reason="needs a git checkout")
def test_no_secret_objects_or_env_files_are_tracked():
    tracked = subprocess.run(
        ["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout.split()
    env_like = re.compile(r"(\.env$|(^|/)\.env\.[^/]+$|\.key$|\.pem$)")
    leaked = [f for f in tracked if env_like.search(f) and not f.endswith("/.env.example")]
    assert not leaked
    for f in tracked:
        if f.endswith((".yaml", ".yml")):
            for obj in _load(ROOT / f):
                assert obj.get("kind") != "Secret", f
    example = (BASE / ".env.example").read_text(encoding="utf-8")
    assert "POSTGRES_PASSWORD=change-me-local-only" in example


def test_pinned_versions_agree_across_files():
    v = _versions()
    kind_cfg = (ROOT / "kind" / "cluster.yaml").read_text(encoding="utf-8")
    assert f"kindest/node:v{v['KUBERNETES_VERSION']}@sha256:" in kind_cfg
    addons = (ROOT / "kind" / "addons" / "kustomization.yaml").read_text(encoding="utf-8")
    assert f"/{v['INGRESS_NGINX_VERSION']}/" in addons
    assert f"/{v['METRICS_SERVER_VERSION']}/" in addons
