"""A tiny HTTP load generator, standard library only.

It sends GET requests from a few threads for a fixed time and prints a summary.
I use it to push CPU up so the HorizontalPodAutoscaler adds pods:

    python -m kfsapp.loadgen --url http://127.0.0.1:8080/work?ms=100 \\
        --host kfs.localhost --duration 120 --concurrency 8
"""

from __future__ import annotations

import argparse
import threading
import time
import urllib.error
import urllib.request
from collections import Counter
from dataclasses import dataclass, field


@dataclass
class Result:
    latencies_ms: list[float] = field(default_factory=list)
    statuses: Counter = field(default_factory=Counter)
    pods: Counter = field(default_factory=Counter)
    elapsed_s: float = 0.0

    @property
    def total(self) -> int:
        return sum(self.statuses.values())

    @property
    def errors(self) -> int:
        return sum(n for code, n in self.statuses.items() if not 200 <= code < 300)


def percentile(values: list[float], pct: float) -> float:
    """Nearest-rank percentile. Returns 0.0 for an empty list."""
    if not values:
        return 0.0
    if not 0 < pct <= 100:
        raise ValueError("pct must be in (0, 100]")
    ordered = sorted(values)
    rank = max(1, -(-len(ordered) * pct // 100))  # ceil without math
    return ordered[int(rank) - 1]


def summarise(result: Result) -> str:
    rps = result.total / result.elapsed_s if result.elapsed_s else 0.0
    lines = [
        f"requests: {result.total}  errors: {result.errors}  "
        f"elapsed: {result.elapsed_s:.1f}s  rate: {rps:.1f}/s",
        f"latency ms: p50 {percentile(result.latencies_ms, 50):.0f}  "
        f"p95 {percentile(result.latencies_ms, 95):.0f}  "
        f"max {max(result.latencies_ms, default=0):.0f}",
        "status codes: " + ", ".join(f"{k}={v}" for k, v in sorted(result.statuses.items())),
        f"distinct pods that answered: {len(result.pods)}",
    ]
    return "\n".join(lines)


def _pod_from_body(body: bytes) -> str | None:
    marker = b'"pod":"'
    start = body.find(marker)
    if start < 0:
        return None
    start += len(marker)
    end = body.find(b'"', start)
    return body[start:end].decode("utf-8", "replace") if end > start else None


def run(url: str, duration_s: float, concurrency: int, host: str | None = None) -> Result:
    result = Result()
    lock = threading.Lock()
    stop_at = time.monotonic() + duration_s
    headers = {"Host": host} if host else {}

    def worker() -> None:
        while time.monotonic() < stop_at:
            req = urllib.request.Request(url, headers=headers)
            t0 = time.perf_counter()
            pod = None
            try:
                with urllib.request.urlopen(req, timeout=10) as resp:
                    code = resp.status
                    pod = _pod_from_body(resp.read())
            except urllib.error.HTTPError as exc:
                code = exc.code
            except (urllib.error.URLError, TimeoutError, ConnectionError):
                code = 0  # no HTTP response at all
            dt = (time.perf_counter() - t0) * 1000
            with lock:
                result.latencies_ms.append(dt)
                result.statuses[code] += 1
                if pod:
                    result.pods[pod] += 1

    started = time.monotonic()
    threads = [threading.Thread(target=worker, daemon=True) for _ in range(concurrency)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    result.elapsed_s = time.monotonic() - started
    return result


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--url", default="http://127.0.0.1:8080/work?ms=100")
    p.add_argument("--host", default="kfs.localhost", help="Host header (Ingress rule)")
    p.add_argument("--duration", type=float, default=120.0, help="seconds")
    p.add_argument("--concurrency", type=int, default=8)
    args = p.parse_args(argv)
    if args.concurrency < 1 or args.duration <= 0:
        p.error("--concurrency must be >= 1 and --duration > 0")
    print(f"load: {args.concurrency} threads for {args.duration:.0f}s -> {args.url}", flush=True)
    result = run(args.url, args.duration, args.concurrency, args.host or None)
    print(summarise(result))
    return 0 if result.total and result.errors < result.total else 1


if __name__ == "__main__":
    raise SystemExit(main())
