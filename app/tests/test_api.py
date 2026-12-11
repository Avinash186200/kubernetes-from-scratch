from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient

from kfsapp.main import app, burn_cpu, get_store
from kfsapp.store import dsn_from_env


class FakeStore:
    def __init__(self, up: bool = True) -> None:
        self.up = up
        self.notes: list[dict] = []

    def ping(self) -> bool:
        return self.up

    def list_notes(self, limit: int) -> list[dict]:
        return list(reversed(self.notes))[:limit]

    def add_note(self, text: str) -> dict:
        note = {
            "id": len(self.notes) + 1,
            "text": text,
            "created_at": datetime.now(UTC).isoformat(),
        }
        self.notes.append(note)
        return note


@pytest.fixture
def store():
    fake = FakeStore()
    app.dependency_overrides[get_store] = lambda: fake
    yield fake
    app.dependency_overrides.clear()


@pytest.fixture
def http(store):
    return TestClient(app)


def test_root_reports_version_and_pod(http):
    body = http.get("/").json()
    assert body["service"] == "kfsapp"
    assert body["version"]
    assert body["pod"]


def test_healthz_does_not_need_database(http, store):
    store.up = False
    assert http.get("/healthz").status_code == 200


def test_readyz_ok_when_database_up(http):
    assert http.get("/readyz").json() == {"status": "ready"}


def test_readyz_503_when_database_down(http, store):
    store.up = False
    assert http.get("/readyz").status_code == 503


def test_add_and_list_notes_newest_first(http):
    assert http.post("/notes", json={"text": "first"}).status_code == 201
    http.post("/notes", json={"text": "second"})
    body = http.get("/notes").json()
    assert [n["text"] for n in body] == ["second", "first"]


def test_list_limit_is_applied(http):
    for i in range(5):
        http.post("/notes", json={"text": f"n{i}"})
    assert len(http.get("/notes?limit=2").json()) == 2


@pytest.mark.parametrize("limit", [0, 101])
def test_list_limit_bounds(http, limit):
    assert http.get(f"/notes?limit={limit}").status_code == 422


@pytest.mark.parametrize("payload", [{}, {"text": ""}, {"text": "x" * 501}])
def test_add_note_validation(http, payload):
    assert http.post("/notes", json=payload).status_code == 422


def test_work_burns_cpu_and_names_pod(http):
    body = http.get("/work?ms=5").json()
    assert body["ms"] == 5
    assert body["rounds"] > 0
    assert body["pod"]


@pytest.mark.parametrize("ms", [0, -1])
def test_work_rejects_non_positive(http, ms):
    assert http.get(f"/work?ms={ms}").status_code == 422


def test_work_respects_configured_limit(http, monkeypatch):
    monkeypatch.setenv("WORK_MAX_MS", "10")
    assert http.get("/work?ms=10").status_code == 200
    assert http.get("/work?ms=11").status_code == 422


def test_burn_cpu_runs_for_roughly_the_requested_time():
    import time

    t0 = time.perf_counter()
    burn_cpu(20)
    elapsed_ms = (time.perf_counter() - t0) * 1000
    assert 20 <= elapsed_ms < 500


def test_dsn_reads_password_file(tmp_path, monkeypatch):
    pw = tmp_path / "pw"
    pw.write_text("from-file\n", encoding="utf-8")
    monkeypatch.setenv("POSTGRES_PASSWORD", "from-env")
    monkeypatch.setenv("POSTGRES_PASSWORD_FILE", str(pw))
    monkeypatch.setenv("POSTGRES_HOST", "dbhost")
    dsn = dsn_from_env()
    assert "password=from-file" in dsn
    assert "host=dbhost" in dsn


def test_dsn_defaults_match_the_kubernetes_service(monkeypatch):
    for var in ("POSTGRES_HOST", "POSTGRES_PORT", "POSTGRES_PASSWORD_FILE"):
        monkeypatch.delenv(var, raising=False)
    monkeypatch.setenv("POSTGRES_PASSWORD", "from-env")
    dsn = dsn_from_env()
    assert "host=postgres" in dsn
    assert "port=5432" in dsn
    assert "password=from-env" in dsn
