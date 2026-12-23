"""Use the installed CLI with a temporary local provider and no real credentials."""
import http.server
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]


class Provider(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        self.rfile.read(int(self.headers['content-length']))
        if not self.path.endswith('/responses'):
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.end_headers()
        if self.server.started.is_set():
            if self.server.completed.is_set():
                if self.server.resume:
                    self.respond("res3", dict(type="message", role="assistant", phase="final_answer", id="msg_followup",
                                              content=[dict(type="output_text", text="Continuing")]))
                    return
                self.server.stop.wait(12)
                return
            self.server.completed.set()
            deadline = time.monotonic() + 10
            while not self.server.release.exists() and time.monotonic() < deadline:
                if self.server.stop.wait(0.05):
                    return
            self.respond("res2", dict(type="message", role="assistant", phase="final_answer", id="msg_fixture",
                                     content=[dict(type="output_text", text="Done")]))
            return
        self.server.started.set()
        item = dict(type="function_call", namespace="functions", name="request_user_input_async",
                    call_id="call_test", arguments=json.dumps(dict(questions=[
                        dict(title="Which version?", options=["A", "B"]), dict(title="Where?")])))
        self.respond("res1", item)

    def respond(self, response_id, item):
        for data in [{'type':'response.created', 'response':{'id':response_id}},
                     {'type':'response.output_item.done', 'item':item},
                     {'type':'response.completed', 'response':{'id':response_id, 'status':'completed', 'output':[item]}}]:
            self.wfile.write(('data: '+json.dumps(data)+'\n\n').encode())


def run():
    cli = shutil.which("codex")
    if not cli:
        raise RuntimeError("Codex CLI required")
    with tempfile.TemporaryDirectory() as build:
        probe = Path(build) / "probe"
        subprocess.run(["xcrun", "swiftc", "-module-cache-path", os.getenv("SWIFT_MODULECACHE_PATH", build+"/modules"),
                        "-swift-version", "5", "-parse-as-library", "Source/CodexClient.swift",
                        "Source/TalkStore.swift", "Tests/Questions.swift", "-o", probe], cwd=ROOT, check=True)
        for mode in ("live", "queue", "message"):
            with tempfile.TemporaryDirectory() as home, http.server.ThreadingHTTPServer(('127.0.0.1', 0), Provider) as server:
                server.started, server.stop = threading.Event(), threading.Event()
                server.resume = mode == "live"
                server.completed = threading.Event()
                server.release = Path(home) / "finish"
                threading.Thread(target=server.serve_forever, daemon=True).start()
                (Path(home) / "config.toml").write_text(
                    'model_provider="fixture"\n[model_providers.fixture]\nname="fixture"\n'
                    f'base_url="http://127.0.0.1:{server.server_port}/v1"\nwire_api="responses"\n')
                try:
                    subprocess.run([probe], cwd=home, timeout=20, check=True,
                                   env=dict(HOME=home, CODEX_HOME=home, AGENTHQ_FIXTURE=home, MODE=mode,
                                            FIXTURE_CLI=cli, TMPDIR=home, PATH="/usr/bin:/bin"))
                finally:
                    server.stop.set()
                    server.shutdown()


if __name__ == "__main__":
    run()
