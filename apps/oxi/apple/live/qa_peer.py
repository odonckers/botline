"""TEST ONLY. Run python3 -B -Es qa_peer.py --demo. Stop with Ctrl-C."""
import json
import os
import socket
import sys
import tempfile

from check import BOT, LOG, THREAD, send

TOOL = "00000000-0000-4000-8000-000000000004"
TURN = "00000000-0000-4000-8000-000000000005"
REQUEST = "00000000-0000-4000-8000-000000000006"
PATCH = """--- a/release.blood
+++ b/release.blood
@@ -1,3 +1,4 @@
 fn release_ready() -> bool {
-    true
+    let checked = verify_notes()
+    checked
 }
--- a/CHANGELOG.md
+++ b/CHANGELOG.md
@@ -1,2 +1,3 @@
-# Unreleased
+# 1.0
+Verify release notes before tagging.
 Keep the existing release checklist.
"""
SHELL = dict(kind="shell", threads=[], bots=[
    dict(id=BOT, name="Rowan · QA demo", standing_thread=THREAD)],
    tasks=[dict(id="qa-task", bot=BOT, title="Verify release", phase="running")])
DETAILS = dict(kind="approval", summary="QA demo · Simulate reading CHANGELOG.md once?",
               scope="Only this demo turn. Neither choice reads a file or runs an action.",
               options=[dict(id="deny", label="Deny"), dict(id="allow_once", label="Allow once")])


def history():
    def item(key, **content):
        return dict(id=key, turn=TURN, content=content, outcome=dict(status="completed"))

    return dict(id=THREAD, title="Verify release · QA demo", role=dict(type="standing", bot=BOT),
                turns=[dict(id=TURN, state=dict(phase="running"))],
                requests=[dict(id=REQUEST, turn=TURN, details=DETAILS)],
                items=[
                    item("question", user_message=dict(text="Rowan, what changed before the release?")),
                    item("intro", harness=dict(kind="text", text="I have a simulated two-file patch. Inspect the tool below to review it.")),
                    item(TOOL, harness=dict(kind="tool", name="QA demo · Inspect release diff")),
                    item("notes", harness=dict(kind="text", text="The release check now depends on the notes. Would you like to simulate a one-time read? Nothing will run.")),
                ])


def serve(peer):
    # Reset on every reconnect. No messages, decisions or identifiers are persisted.
    sub = None
    answered = False
    seq, version = 7, 1

    def emit(**event):
        nonlocal seq, version
        seq += 1
        version += 1
        send(peer, type="event", subscription=sub, previous=seq-1, sequence=seq,
             body=dict(kind="thread", version=version, event=event))

    with peer.makefile("rb") as stream:
        hello = False
        while True:
            size = int.from_bytes(stream.read(4), "big")
            if not 0 < size <= 1_048_576:
                return
            msg = json.loads(stream.read(size))
            if not hello:
                if msg["type"] != "hello":
                    return
                send(peer, type="hello", protocol=1, server="Oxi QA demo", role="operator",
                     log_id=LOG, heartbeat_ms=10000)
                hello = True
                continue
            if msg["type"] == "heartbeat":
                send(peer, type="heartbeat")
                continue
            if msg["type"] == "credit":
                continue
            if msg["type"] != "request":
                return
            body, call = msg["body"], msg["id"]
            method = body["method"]
            if method == "subscribe_management":
                send(peer, type="snapshot", subscription=body["subscription"], sequence=7, body=SHELL)
                continue
            if method == "subscribe" and sub is None and body["target"].get("thread") == THREAD:
                sub = body["subscription"]
                send(peer, type="snapshot", subscription=sub, sequence=seq, body=dict(
                    kind="thread", stream=dict(id=THREAD, version=version, thread=history())))
                continue
            if not sub or body.get("thread") != THREAD:
                return
            if method == "item_output":
                match = body.get("item") == TOOL
                print("inspection matched" if match else "inspection ignored", flush=True)
                capture = dict(kind="tool", output=PATCH, is_error=False) if match else None
                send(peer, type="response", id=call, body=dict(kind="item_output", result=capture))
                continue
            if method != "thread_command":
                return
            command = body["command"]
            answer = command.get("answer", {})
            if command.get("type") == "send_message":
                category = "message"
            elif (command.get("type") == "answer_request" and not answered
                  and command.get("request") == REQUEST and answer.get("kind") == "choose"
                  and answer.get("option") in ("deny", "allow_once")):
                category = answer["option"]
                answered = True
            else:
                print("ignored", flush=True)
                send(peer, type="response", id=call,
                     body=dict(kind="outcome", result="rejected", rejection=dict(type="request_not_open")))
                continue
            print("simulated", category, flush=True)
            send(peer, type="response", id=call, body=dict(kind="outcome", result="accepted",
                                                          events=1 if category == "message" else 2))
            if category != "message":
                emit(type="request_resolved", turn=TURN, request=REQUEST,
                     resolution=dict(kind="answered", answer=dict(kind="choose", option=category)))
            emit(type="item_recorded", item=f"reply-{seq}", turn=TURN, outcome=dict(status="completed"),
                 content=dict(kind="text", text="QA demo · Input received. No files read, commands run or permissions granted."))


if __name__ == "__main__":
    if sys.argv[1:] != ["--demo"]:
        raise SystemExit("Use --demo to start the temporary QA peer.")
    os.umask(0o077)
    base = "/private/tmp" if sys.platform == "darwin" else "/tmp"
    try:
        with tempfile.TemporaryDirectory(prefix="oxi-qa-", dir=base) as root, socket.socket(socket.AF_UNIX) as listener:
            path = os.path.join(root, "demo.sock")
            listener.bind(path)
            listener.listen(1)
            print(path, flush=True)
            while True:
                with listener.accept()[0] as peer:
                    try:
                        serve(peer)
                    except (OSError, ValueError, KeyError, AttributeError, TypeError, RecursionError):
                        pass
    except KeyboardInterrupt:
        pass
