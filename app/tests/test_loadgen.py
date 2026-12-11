import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest

from kfsapp import loadgen


@pytest.mark.parametrize(
    ("values", "pct", "expected"),
    [
        ([], 50, 0.0),
        ([7.0], 95, 7.0),
        ([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 50, 5),
        ([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 95, 10),
        ([10, 1, 5], 100, 10),
    ],
)
def test_percentile_nearest_rank(values, pct, expected):
    assert loadgen.percentile(values, pct) == expected


def test_percentile_rejects_bad_pct():
    with pytest.raises(ValueError):
        loadgen.percentile([1.0], 0)


def test_pod_is_read_from_json_body():
    assert loadgen._pod_from_body(b'{"ms":5,"pod":"kfs-app-abc"}') == "kfs-app-abc"
    assert loadgen._pod_from_body(b'{"ms":5}') is None


class _Handler(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802 (http.server API)
        if self.headers.get("Host") != "kfs.localhost":
            self.send_response(404)
            self.end_headers()
            return
        body = json.dumps({"pod": "pod-1"}, separators=(",", ":")).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


@pytest.fixture
def server():
    srv = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    yield f"http://127.0.0.1:{srv.server_address[1]}/work"
    srv.shutdown()
    srv.server_close()


def test_run_counts_requests_and_pods(server):
    result = loadgen.run(server, duration_s=0.3, concurrency=2, host="kfs.localhost")
    assert result.total > 0
    assert result.errors == 0
    assert dict(result.pods) == {"pod-1": result.total}
    assert "distinct pods that answered: 1" in loadgen.summarise(result)


def test_run_records_http_errors(server):
    result = loadgen.run(server, duration_s=0.2, concurrency=1, host="wrong.host")
    assert result.total > 0
    assert result.errors == result.total
    assert set(result.statuses) == {404}


def test_main_exit_code(server, capsys):
    assert loadgen.main(["--url", server, "--duration", "0.2", "--concurrency", "1"]) == 0
    assert "requests:" in capsys.readouterr().out
    assert loadgen.main(["--url", server, "--host", "x", "--duration", "0.2"]) == 1
