"""Linux integration check. Run BOTD_BIN=/path/to/botd python3 tests/daemon.py
as a non-root user with PostgreSQL 16+ tools and cargo on PATH. Fetch the
locked Rust dependencies first. No existing botd profile or model key is used.
"""

from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time
import uuid

DESKTOP = Path(__file__).resolve().parents[1]
TEST = "daemon_test::send_and_reattach"


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def respond(self, data, kind):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.respond(b'{"object":"list","data":[{"id":"fixture","object":"model"}]}',
                     "application/json")

    def do_POST(self):
        self.server.calls += 1
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        prompt = f"Check build {self.server.bot}"
        if (self.path != "/v1/chat/completions" or request.get("stream") is not True
                or not any(m["role"] == "user" and prompt in json.dumps(m["content"])
                           for m in request["messages"])):
            self.send_error(400)
            return

        def packet(delta, finish=None):
            chunk = dict(id="chatcmpl-lab", object="chat.completion.chunk",
                         model="fixture", created=int(time.time()),
                         choices=[dict(index=0, delta=delta, finish_reason=finish)])
            return b"data: " + json.dumps(chunk).encode() + b"\n\n"

        body = (packet(dict(role="assistant", content="Build ")) +
                packet(dict(content=f"{self.server.bot} passed")) +
                packet({}, "stop") + b"data: [DONE]\n\n")
        self.respond(body, "text/event-stream")


def profile(home, server):
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "USER": "botline"}
    for name in ["CONFIG_HOME", "DATA_HOME", "STATE_HOME", "CACHE_HOME", "RUNTIME_DIR"]:
        folder = home / name
        folder.mkdir(mode=0o700)
        env["XDG_" + name] = str(folder)
    config = home / "CONFIG_HOME/botd"
    (config / "bots").mkdir(parents=True)
    (config / "bots/chief.toml").write_text(
        f'id = "{server.bot}"\ninstructions = "Check builds."\n')
    (config / "config.toml").write_text(f"""
[memory]
server = "off"
[threads]
default_model = "local/fixture"
[providers.local]
api = "openai"
model = "fixture"
base_url = "http://127.0.0.1:{server.server_port}/v1"
[profiles.local]
harness = "botd"
provider = "local"
""")
    return env


@contextmanager
def serving(binary, home, env):
    route = home / "RUNTIME_DIR/botd/server.sock"
    proc = subprocess.Popen([binary, "serve"], env=env, cwd=home, stdin=subprocess.DEVNULL)
    try:
        deadline = time.monotonic() + 40
        while not route.is_socket():
            if proc.poll() is not None or time.monotonic() > deadline:
                raise RuntimeError("disposable botd did not start")
            time.sleep(0.05)
        yield route
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=30)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
                raise
    if proc.returncode:
        raise RuntimeError(f"botd did not exit cleanly ({proc.returncode})")


def exercise(binary, server, home):
    env = profile(home, server)
    thread = None
    for stage in ["send", "restore"]:
        print(f"Rune desktop stage {stage}", flush=True)
        with serving(binary, home, env) as route:
            inventory = subprocess.check_output([binary, "bots", "--json"], cwd=home,
                                                env=env, timeout=10)
            bot, = json.loads(inventory)
            if bot["id"] != server.bot or not bot["standing_thread"]:
                raise RuntimeError("unexpected bot")
            if thread and bot["standing_thread"] != thread:
                raise RuntimeError("standing thread changed after restart")
            thread = bot["standing_thread"]
            test_env = dict(os.environ, BOTLINE_ROUTE=str(route), BOTLINE_TEST_STAGE=stage,
                            BOTLINE_TEST_BOT=server.bot, BOTLINE_TEST_THREAD=thread)
            result = subprocess.run(
                ["cargo", "test", "--locked", "--offline", "--bin", "botline",
                 "--", "--ignored", "--exact", TEST],
                cwd=DESKTOP, env=test_env, stdout=subprocess.PIPE, text=True, timeout=300)
            print(result.stdout, flush=True)
            result.check_returncode()
            if "1 passed" not in result.stdout:
                raise RuntimeError("expected the ignored Rune test to run")
        if server.calls != 1:
            raise RuntimeError(f"expected one provider request, observed {server.calls}")


def main():
    if os.geteuid() == 0 or not os.environ.get("BOTD_BIN"):
        raise SystemExit("Run as a non-root user and set BOTD_BIN to the botd executable")
    binary = Path(os.environ["BOTD_BIN"]).resolve(strict=True)
    with HTTPServer(("127.0.0.1", 0), Provider) as server:
        server.bot = str(uuid.uuid4())
        server.calls = 0
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            with tempfile.TemporaryDirectory(prefix="botline-", dir="/tmp") as temp:
                exercise(binary, server, Path(temp))
        finally:
            server.shutdown()
            worker.join()
    print("Rune send, reattachment and daemon restart passed with one provider request.")


if __name__ == "__main__":
    main()
