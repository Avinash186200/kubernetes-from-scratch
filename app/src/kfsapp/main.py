"""HTTP API: liveness, readiness, a tiny notes resource and a CPU-burn endpoint."""

from __future__ import annotations

import hashlib
import os
import socket
import time
from functools import lru_cache
from typing import Annotated

from fastapi import Depends, FastAPI, HTTPException, Query
from pydantic import BaseModel, Field

from . import __version__
from .store import PostgresStore, Store, dsn_from_env

app = FastAPI(title="kfsapp", version=__version__)


@lru_cache(maxsize=1)
def get_store() -> Store:
    return PostgresStore(dsn_from_env())


StoreDep = Annotated[Store, Depends(get_store)]


def work_max_ms() -> int:
    """Upper bound for /work, from the WORK_MAX_MS env var (set in the ConfigMap)."""
    return int(os.environ.get("WORK_MAX_MS", "200"))


class NoteIn(BaseModel):
    text: str = Field(min_length=1, max_length=500)


@app.get("/")
def root() -> dict:
    """Name, version and the pod that answered. Handy to watch a rollout or a scale-out."""
    return {"service": "kfsapp", "version": __version__, "pod": socket.gethostname()}


@app.get("/healthz")
def healthz() -> dict:
    """Liveness: the process is up. Never touches the database."""
    return {"status": "ok"}


@app.get("/readyz")
def readyz(store: StoreDep) -> dict:
    """Readiness: the database answers. Returns 503 if it does not."""
    if not store.ping():
        raise HTTPException(status_code=503, detail="database unavailable")
    return {"status": "ready"}


@app.get("/notes")
def list_notes(store: StoreDep, limit: Annotated[int, Query(ge=1, le=100)] = 20) -> list[dict]:
    return store.list_notes(limit)


@app.post("/notes", status_code=201)
def add_note(note: NoteIn, store: StoreDep) -> dict:
    return store.add_note(note.text)


def burn_cpu(ms: int) -> int:
    """Hash in a loop for about `ms` milliseconds. Returns the number of rounds."""
    deadline = time.perf_counter() + ms / 1000
    digest = b"kfs"
    rounds = 0
    while time.perf_counter() < deadline:
        digest = hashlib.sha256(digest).digest()
        rounds += 1
    return rounds


@app.get("/work")
def work(ms: Annotated[int, Query(ge=1)] = 50) -> dict:
    """Spend CPU on purpose so the HorizontalPodAutoscaler has something to react to."""
    limit = work_max_ms()
    if ms > limit:
        raise HTTPException(status_code=422, detail=f"ms must be <= {limit}")
    return {"ms": ms, "rounds": burn_cpu(ms), "pod": socket.gethostname()}
