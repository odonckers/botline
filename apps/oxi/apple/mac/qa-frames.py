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
import qa_peer
from qa_peer import BOT, TOOL, REQUEST, serve
from check import scope


# Use the Heme approval shape on the isolated peer. Review and Back only.
original_history = qa_peer.history


def heme_history():
    thread = original_history()
    thread["requests"][0]["details"] = dict(
        kind="approval", action="file_read", summary="note.txt",
        options=[dict(id="once", label="Allow once", description="allow_once"),
                 dict(id="reject", label="Reject", description="reject_once")])
    thread["items"][1]["content"] = dict(harness=dict(
        kind="assistant_message", text="I have a simulated two-file patch to review."))
    thread["items"][3]["content"]["harness"]["text"] = "May I read note.txt in this simulation?"
    return thread


qa_peer.history = heme_history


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
    with socket.socket(socket.AF_UNIX) as closed:
        closed.bind(path + ".closed")
    for suffix in (".missing", ".closed"):
        event("browse", path=path + suffix)
        assert not view["online"] and view["catalog"] and view["route"] == path + suffix
        assert view["status"] == "Cannot verify local socket" and not view["display"]["error"]
        frames["empty"].append(view)
    event("browse", path=path)
    wait(lambda d: d["bots"])
    assert view["online"] and view["route"] == path
    frames["empty"].append(view)
    event("bot", id=BOT)
    wait(lambda d: len(d["actions"]) == 2)
    assert [i["kind"] for i in view["display"]["items"]] == ["user_message", "assistant_message", "tool", "text"]
    assert view["display"]["items"][1]["text"] == "I have a simulated two-file patch to review."
    assert json.loads(view["display"]["pending"][0]["details"]) == heme_history()["requests"][0]["details"]
    assert {a["option"] for a in view["display"]["actions"]} == {"once", "reject"}
    capture("request")
    event("output", item=TOOL)
    wait(lambda d: len(d["changes"]["files"]) == 2)
    capture("changes")
    capture("split")
    event("choose", request=REQUEST, option="reject")
    assert view["review"] and view["option"] == "reject"
    capture("review")
    event("back", request=REQUEST, option="reject", review=view["review"])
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
    failure = 0
    for name, frames in samples.items():
        if os.environ.get("OXI_QA_WIDTH_ONLY") == "1" and name not in ("changes", "split"):
            continue
        for theme in ("--light", "--dark"):
            result = subprocess.run([sys.argv[3], name, theme, os.path.abspath(name)],
                                    input=json.dumps(frames).encode(), timeout=12)
            if result.returncode:
                print(name, theme, "exit", result.returncode, file=sys.stderr)
                failure = failure or result.returncode
    raise SystemExit(failure)
