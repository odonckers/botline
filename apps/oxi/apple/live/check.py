"""Drive the compiled Blood entry through its test-only host and private Unix sockets."""
import json
import os
import select
import socket
import struct
import sys
import subprocess
import tempfile
from contextlib import ExitStack
from pathlib import Path

THREAD = "00000000-0000-4000-8000-000000000001"
LOG = "00000000-0000-4000-8000-000000000002"
BOT = "00000000-0000-4000-8000-000000000003"
ROOT = Path(__file__).resolve().parent
BINARY = ROOT / ".blood" / ("oxi-mac-fixture" if sys.argv[1:] == ["mac-fixture"] else "oxi-fixture")


def send(peer, **frame):
    data = json.dumps(frame).encode()
    peer.sendall(struct.pack(">I", len(data)) + data)


def read(peer):
    size, = struct.unpack(">I", peer.recv(4, socket.MSG_WAITALL))
    return json.loads(peer.recv(size, socket.MSG_WAITALL))


def quiet(peer):
    assert not select.select([peer], [], [], 0)[0]


def scope(view):
    return {k: view[k] for k in ("binding", "route", "selection", "epoch")}


def exercise(stack, app, directory):
    def snapshot():
        assert select.select([app.stdout], [], [], 10)[0], "missing snapshot"
        view = json.loads(app.stdout.readline())
        assert all(isinstance(v, str) for v in scope(view).values()) and view["binding"]
        return view

    view = snapshot()

    def event(kind, **fields):
        nonlocal view
        event = {} if kind == "tick" else scope(view)
        event.update(type=kind, **fields)
        app.stdin.write(json.dumps(event).encode() + b"\n")
        app.stdin.flush()
        view = snapshot()

    def listen(name):
        server = stack.enter_context(socket.socket(socket.AF_UNIX))
        server.settimeout(3)
        server.bind(os.path.join(directory, name))
        server.listen()
        return server

    def accept(server, log=LOG):
        peer = stack.enter_context(server.accept()[0])
        peer.settimeout(3)
        assert read(peer)["type"] == "hello"
        send(peer, type="hello", protocol=1, server="Hudson", role="operator",
             log_id=log, heartbeat_ms=10000)
        event("tick")
        return peer

    def browse(server, switch=False):
        if not switch:
            event("browse", path=server.getsockname())
        peer = accept(server)
        assert read(peer)["body"]["method"] == "subscribe_management"
        send(peer, type="snapshot", subscription=1, sequence=7, body=dict(
            kind="shell", bots=[dict(id=BOT, name="Rowan", standing_thread=THREAD)],
            threads=[dict(id=THREAD, project=LOG, title="Release", archived=False)]))
        event("tick")
        if not switch:
            assert THREAD in json.dumps(view["display"])
        assert view["route"] == server.getsockname()

    def conversation(server, switch=False, sensitive=False):
        if not switch:
            event("reopen", thread=THREAD)
        peer = accept(server)
        assert read(peer)["body"]["target"]["thread"] == THREAD
        assert read(peer)["type"] == "credit"
        request = dict(id="r", turn="u", details=dict(kind="approval", summary="Read CHANGELOG.md",
                       options=[dict(id="one", label="Allow once"), dict(id="no", label="Deny")]))
        thread = dict(id=THREAD, project=LOG, title="Release", requests=[request],
                      turns=[dict(id="u", state=dict(phase="running"))],
                      items=[dict(id="m", turn="u", content=dict(user_message=dict(text="Verify release")))])
        if "--changes" in sys.argv:
            thread["items"].append(dict(id=BOT, turn="u", content=dict(harness=dict(kind="tool", name="diff"))))
        if focused:
            last = "Token: synthetic" if sensitive else "Release checked"
            thread["items"].extend([
                dict(id="reply", turn="u", content=dict(harness=dict(kind="assistant_message", text=last))),
                dict(id="tool", turn="u", content=dict(harness=dict(kind="tool", name="Internal tool")))])
        send(peer, type="snapshot", subscription=1, sequence=7, body=dict(
            kind="thread", stream=dict(id=THREAD, version=1, thread=thread)))
        event("tick")
        assert view["display"]["items"][0]["text"] == "Verify release"
        if focused:
            reply = view["display"]["items"][1]
            assert reply["kind"] == "assistant_message" and reply["text"] == last
        assert "CHANGELOG.md" in view["display"]["actions"][0]["details"]
        assert view["display"]["actions"][0]["binding"] == view["binding"]
        assert view["display"]["actions"][0]["consequence"]
        return peer

    a, b = listen("a"), listen("b")
    focused = "--conversations" in sys.argv
    if "--changes" in sys.argv:
        def empty():
            assert view["display"]["changes"] == {"files": [], "truncated": False}

        def capture(peer):
            event("output", item=BOT)
            request = read(peer)
            assert request["body"]["method"] == "item_output"
            assert request["body"]["item"] == BOT
            return request["id"]

        empty()
        browse(a)
        peer = conversation(a)
        empty()
        old = scope(view)
        event("output", item=LOG)
        quiet(peer)
        call = capture(peer)
        result = dict(kind="tool", is_error=False, output="--- a/file\n+++ b/file\n@@ -1 +1 @@\n-old\n+new\n")
        send(peer, type="response", id=call, body=dict(kind="item_output", result=result))
        event("tick")
        file, = view["display"]["changes"]["files"]
        assert file["path"] == "file" and file["added"] == file["removed"] == 1
        assert file["lines"][-1]["text"] == "new"
        assert "+new" not in json.dumps(view["conversations"])
        call = capture(peer)
        send(peer, type="event", subscription=1, previous=7, sequence=8,
             body=dict(kind="thread", version=2, command="cmd", recorded_at=1, event=dict(type="interrupt_requested", turn="u")))
        send(peer, type="response", id=call, body=dict(kind="item_output", result=result))
        event("tick")
        event("tick")
        assert view["display"]["live"] and view["epoch"] != old["epoch"]
        empty()
        browse(b)
        peer = conversation(b)
        empty()
        event("output", item=BOT, **old)
        quiet(peer)
        call = capture(peer)
        send(peer, type="response", id=call, body=dict(kind="item_output", result=result))
        event("tick")
        assert view["display"]["changes"]["files"]
        send(peer, type="error", code="unauthenticated", message="revoked")
        event("tick")
        assert not view["display"]["verified"]
        empty()
        return
    if focused:
        assert view["conversations"][0]["key"] == ""
    browse(a)
    before = scope(view)
    if focused:
        bot, plain = view["conversations"]
        assert bot["key"] and plain["key"] and plain["key"] != bot["key"]
        assert a.getsockname() not in plain["key"]
    event("bot", id="Rowan")
    assert scope(view) == before
    event("bot", id=BOT)
    standing = accept(a)
    assert read(standing)["body"]["method"] == "subscribe_management"
    send(standing, type="snapshot", subscription=1, sequence=7, body=dict(
        kind="shell", bots=[dict(id=BOT, name="Rowan", standing_thread=THREAD)],
        tasks=[dict(id="task", bot=BOT, title="Checks", phase="running")]))
    event("tick")
    assert read(standing)["body"]["target"]["thread"] == THREAD
    assert read(standing)["type"] == "credit"
    thread = dict(id=THREAD, title="Release", role=dict(type="standing", bot=BOT),
                  requests=[], turns=[], items=[])
    send(standing, type="snapshot", subscription=2, sequence=8, body=dict(
        kind="thread", stream=dict(id=THREAD, version=1, thread=thread)))
    event("tick")
    assert view["display"]["bot"] == BOT and view["display"]["writable"]
    if focused:
        selected = view["conversations"][0]
        assert selected["selected"] and selected["key"] == bot["key"]
        assert selected["tasks"] == [dict(id="task", title="Checks", status="running")]
        event("reopen", thread=THREAD, **before)
        quiet(standing)
        event("reopen", thread=THREAD)
        browse(a, switch=True)
        peer = conversation(a, switch=True)
        row = view["conversations"][1]
        assert row["selected"] and row["key"] == plain["key"]
        assert row["preview"] == "Release checked" and not row["tasks"]
        browse(a)
        assert view["conversations"][1]["preview"] == "Release checked"
        conversation(a)
        assert view["conversations"][1]["preview"] == "Release checked"
        browse(b)
        other = view["conversations"][1]
        assert row["title"] == other["title"] and other["key"] != row["key"]
        assert not other["preview"]
        peer = conversation(b, sensitive=True)
        assert not view["conversations"][1]["preview"]
        send(peer, type="error", code="unauthenticated", message="revoked")
        event("tick")
        assert not view["conversations"][0]["key"]
        assert "Verify release" not in json.dumps(view["conversations"])
        browse(b)
        assert not view["conversations"][1]["preview"]
        return
    event("disconnect")
    assert not view["online"] and not view["display"]["verified"]
    event("reconnect")
    changed = accept(a, BOT)
    assert changed.recv(1) == b""
    assert not view["online"] and view["display"]["error"] == "identity_changed"
    browse(a)
    first = conversation(a)
    event("draft", text="Check the tag")
    event("choose", request="r", option="invented")
    assert not view["review"]
    event("choose", request="r", option="one")
    prior = dict(scope(view), request="r", option="one", review=view["review"])
    assert prior["review"]
    quiet(first)
    browse(b)
    second = conversation(b)
    assert "Check the tag" not in json.dumps(view)
    event("confirm", **prior)
    quiet(second)
    event("draft", text="Check B")
    event("send", text="Check B")
    command = read(second)
    assert command["body"]["command"]["message"]["text"] == "Check B"
    event("browse", path=a.getsockname())
    assert view["route"] == b.getsockname()
    send(second, type="response", id=command["id"], body=dict(kind="outcome", result="accepted", events=1))
    event("tick")
    assert view["draft"] == "" and view["display"]["result"] == "accepted"
    event("choose", request="r", option="one")
    revoked = dict(request="r", option="one", review=view["review"])
    send(second, type="error", code="unauthenticated", message="revoked")
    event("confirm", **revoked)
    assert second.recv(1) == b"" and not view["display"]["actions"]
    event("browse", path=b.getsockname())
    changed = accept(b, BOT)
    assert changed.recv(1) == b"" and view["display"]["error"] == "identity_changed"
    browse(b)
    allowed = conversation(b)
    event("choose", request="r", option="one")
    assert view["review"] and view["option"] == "one"
    quiet(allowed)
    event("confirm", request="r", option="one", review=view["review"])
    grant = read(allowed)
    assert grant["body"]["thread"] == THREAD
    assert grant["body"]["command"] == dict(type="answer_request", request="r",
                                               answer=dict(kind="choose", option="one"))
    send(allowed, type="response", id=grant["id"], body=dict(kind="outcome", result="accepted", events=1))
    event("tick")
    assert not view["review"] and not view["display"]["resolved"]
    browse(a)
    peer = conversation(a)
    assert view["draft"] == "Check the tag"
    event("send", text="wrong draft")
    quiet(peer)
    event("choose", request="r", option="no")
    dismissed = dict(request="r", option="no", review=view["review"])
    event("back", **dismissed)
    assert not view["review"]
    event("choose", request="r", option="no")
    event("confirm", **dismissed)
    quiet(peer)
    token = view["review"]
    assert token and token != prior["review"]
    answer = dict(request="r", option="no", review=token)
    for field in (*scope(view), *answer):
        event("confirm", **{**answer, field: "wrong"})
        quiet(peer)
    event("confirm", **answer, epoch=int(view["epoch"]))
    quiet(peer)
    event("confirm", **answer)
    frame = read(peer)
    assert frame["body"]["command"]["answer"]["option"] == "no"
    event("confirm", **answer)
    quiet(peer)
    peer.close()
    event("tick")
    event("browse", path=b.getsockname())
    assert view["route"] == a.getsockname()  # lost reply blocks switching


if __name__ == "__main__":
    with ExitStack() as stack:
        directory = stack.enter_context(tempfile.TemporaryDirectory(prefix="oxi-", dir="/private/tmp" if os.uname().sysname == "Darwin" else None))
        app = stack.enter_context(subprocess.Popen([BINARY], stdin=subprocess.PIPE, stdout=subprocess.PIPE))
        stack.callback(app.kill)
        exercise(stack, app, directory)
        app.stdin.close()
        assert app.wait(timeout=5) == 0
        assert subprocess.run([BINARY], input=b"x" * 65537 + b"\n",
                              stdout=subprocess.DEVNULL, timeout=5).returncode == 2
        print("live ABI and socket checks passed")
