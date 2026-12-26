"""Test only. Drive #13's fixture against its isolated synthetic peer."""
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time

sys.path.insert(0, sys.argv[1])
from qa_peer import BOT, TOOL, REQUEST, serve
from check import scope


def connect(listener):
    for _ in range(2):
        with listener.accept()[0] as peer:
            serve(peer)


def run(app, path):
    def snapshot():
        return json.loads(app.stdout.readline())

    view = snapshot()
    initial = view

    def event(kind, **args):
        nonlocal view
        guard = {} if kind == "tick" else scope(view)
        app.stdin.write(json.dumps(dict(guard, type=kind, **args)).encode() + b"\n")
        app.stdin.flush()
        view = snapshot()

    def wait(ready):
        for _ in range(50):
            if ready(view["display"]):
                return
            time.sleep(.02)
            event("tick")
        raise RuntimeError("missing QA projection")

    frames = {}

    def capture(name):
        frames[name] = [initial] if name == "empty" else [initial, view]

    capture("empty")
    event("browse", path=path)
    wait(lambda d: d["bots"])
    event("bot", id=BOT)
    wait(lambda d: len(d["actions"]) == 2)
    assert [i["kind"] for i in view["display"]["items"]] == ["user_message", "text", "tool", "text"]
    capture("request")
    event("output", item=TOOL)
    wait(lambda d: len(d["changes"]["files"]) == 2)
    capture("changes")
    capture("split")
    event("choose", request=REQUEST, option="deny")
    assert view["review"] and view["option"] == "deny"
    capture("review")
    event("back", request=REQUEST, option="deny", review=view["review"])
    assert not view["review"] and len(view["display"]["actions"]) == 2
    return frames


with tempfile.TemporaryDirectory(dir="/tmp") as root, socket.socket(socket.AF_UNIX) as listener:
    path = root + "/demo.sock"
    listener.bind(path)
    listener.listen(1)
    threading.Thread(target=connect, args=(listener,), daemon=True).start()
    with subprocess.Popen([sys.argv[2]], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as fixture:
        try:
            samples = run(fixture, path)
        finally:
            fixture.kill()

if len(sys.argv) == 4:
    for name, frames in samples.items():
        for theme in ("--light", "--dark"):
            subprocess.run([sys.argv[3], name, theme, os.path.abspath(name)],
                           input=json.dumps(frames).encode(), check=True, timeout=12)
