"""Disposable Linux pairing, daemon restart and device revocation. Run with BOTD_BIN."""
from pathlib import Path
import json
import os
import runpy
import socket
import subprocess
import tempfile
import time
from types import SimpleNamespace
import uuid

lab = SimpleNamespace(**runpy.run_path(str(Path(__file__).with_name("daemon.py"))))
TEST = "daemon_test::pair_and_restore"


def exercise(binary, role, home):
    def cli(*args):
        return subprocess.check_output([binary, *args], env=env, cwd=home, timeout=15)

    def wait(stage):
        until = time.monotonic() + 45
        while not (home / stage).exists():
            if child.poll() is not None or time.monotonic() > until:
                raise RuntimeError(f"Rune stopped before {stage}")
            time.sleep(0.04)

    def resume(stage):
        (home / f"{stage}-done").touch()

    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        address = "127.0.0.1:" + str(sock.getsockname()[1])
    env = lab.profile(home, SimpleNamespace(bot=str(uuid.uuid4()), server_port=1))
    config = home / "CONFIG_HOME/botd"
    with (config / "config.toml").open("a") as f:
        f.write(f'\n[server]\nname="nas"\nlisten=["{address}"]\n')
    with (config / "bots/chief.toml").open("a") as f:
        f.write('contact="public"\n')
    (config / "bots/scout.toml").write_text(
        f'id="{uuid.uuid4()}"\ninstructions="Check changes."\ncontact="public"\n')
    child = None
    try:
        with lab.serving(binary, home, env):
            bots = json.loads(cli("bots", "--json"))
            if len(bots) != 2 or not all(b["standing_thread"] for b in bots):
                raise RuntimeError("expected two standing conversations")
            offer = json.loads(cli("pair", "--role", role, "--address", address, "--json"))
            settings = dict(os.environ, BOTLINE_ROUTE="", RUNE_CREDENTIALS="memory",
                            BOTLINE_TEST_ROLE=role,
                            BOTLINE_TEST_ADDRESS=address, BOTLINE_TEST_SYNC=str(home))
            child = subprocess.Popen(["cargo", "test", "--locked", "--offline", "--bin", "botline",
                                      "--", "--ignored", "--exact", TEST, "--nocapture"],
                                     cwd=lab.DESKTOP, env=settings, stdin=subprocess.PIPE)
            child.stdin.write((offer["uri"] + "\n").encode())
            child.stdin.close()
            wait("paired")
            device, = json.loads(cli("devices", "--json"))
            if device["role"] != role:
                raise RuntimeError("wrong device role")
        with lab.serving(binary, home, env):
            resume("paired")
            wait("reopened")
            cli("devices", "revoke", device["device"])
            resume("reopened")
            if child.wait(timeout=30) != 0 or json.loads(cli("devices", "--json")):
                raise RuntimeError("revocation check failed")
        print("Paired, reconnected to the second tab and refused revoked access for", role)
    finally:
        if child is not None and child.poll() is None:
            child.terminate()
            child.wait(timeout=10)


if __name__ == "__main__":
    if os.geteuid() == 0 or not os.environ.get("BOTD_BIN"):
        raise SystemExit("Set BOTD_BIN and use a non-root test account")
    binary = Path(os.environ["BOTD_BIN"]).resolve(strict=True)
    subprocess.run(["cargo", "test", "--locked", "--offline", "--bin", "botline", "--no-run"],
                   cwd=lab.DESKTOP, check=True)
    for role in ("observer", "operator"):
        with tempfile.TemporaryDirectory(prefix="botline-pair-", dir="/tmp") as temp:
            exercise(binary, role, Path(temp))
