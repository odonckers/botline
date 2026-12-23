"""Loopback-only botd protocol fixture. Each launch generates a fresh pin."""
import asyncio
import hashlib
import hmac
import json
import ssl
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import UUID, uuid5

TOKEN = "bdt_" + "a" * 64
CODE = "0123456789ABCDEF"
LOG = "0190a000-0000-7000-8000-000000000000"
PORT = 46173
revoked = set()
BOTS = [
    dict(id="0190a000-0000-7000-8000-000000000001", name="chief", avatar="orbit", standing_thread="0190a000-0000-7000-8000-000000000011"),
    dict(id="0190a000-0000-7000-8000-000000000002", name="it", avatar="future", standing_thread="0190a000-0000-7000-8000-000000000012"),
]


EMPTY = dict(id="0190a000-0000-7000-8000-000000000003", name="notes", avatar="blink",
             standing_thread="0190a000-0000-7000-8000-000000000013")

TASK = "0190a000-0000-7000-8000-000000000021"
WORKER = "0190a000-0000-7000-8000-000000000031"
REQUEST = "0190a000-0000-7000-8000-000000000041"
DENIAL = dict(kind="answered", answer=dict(kind="choose", option="deny"))
answered = set()


def record_id(namespace, name):
    return str(uuid5(UUID(namespace), name))


def task_frames():
    pending = REQUEST not in answered
    job = dict(id=TASK, bot=BOTS[0]["id"], title="Check archive", phase="working",
               needs_user=pending, open_decisions=int(pending), threads=[WORKER], journal_len=2,
               created_at=1, updated_at=2 if pending else 3)
    other = dict(job, id="0190a000-0000-7000-8000-000000000022", bot=BOTS[1]["id"],
                 title="Other bot task", threads=[], journal_len=0, needs_user=False, open_decisions=0)
    # Shell rows arrive in ID order so the SDK can fold later upserts in place.
    shell = dict(kind="shell", projects=[], threads=[], decisions=[], bots=BOTS, tasks=[job, other])
    home = BOTS[0]["standing_thread"]
    detail = snapshot(dict(kind="thread", thread=home), BOTS, worker=WORKER)
    stream = detail["stream"]
    thread = stream["thread"]
    thread["role"] = dict(type="worker", bot=job["bot"], task=TASK, parent=home)
    thread["permission_mode"] = "approval_required"
    thread["items"][1]["content"]["harness"]["text"] = "Worker verified the archive."
    turn = thread["turns"][0]["id"]
    details = dict(kind="approval", action="command", summary="Run swift test",
                   options=[dict(id="allow", label="Allow once"), dict(id="deny", label="Deny")])
    thread["requests"] = [dict(id=REQUEST, turn=turn, details=details, resolution=None if pending else DENIAL)]
    if pending:
        shell["decisions"] = [dict(request=REQUEST, task=TASK, thread=WORKER, project=thread["project"],
                                   turn=turn, details=details, raised_at=2)]
    else:
        stream["version"] = 6
        thread["last_activity_at"] = 3
    return shell, detail


def snapshot(target, bots, worker=None):
    if target["kind"] != "thread":
        raise ValueError("Contact flow must not read inventory")
    home = target["thread"]
    summary = next(b for b in bots if b["standing_thread"] == home)
    tid = worker or home
    turn_id = record_id(tid, "turn")
    prompt = record_id(tid, "prompt")
    turn = dict(id=turn_id, ordinal=1, prompt=prompt, ran=True, state=dict(phase="running"),
                interrupt_requested=False, prompt_dropped=False)
    items = [
        dict(id=prompt, turn=turn_id, content=dict(user_message=dict(text="How did the backup go?" if summary["name"] == "chief" else "Hello it"))),
        dict(id=record_id(tid, "answer"), turn=turn_id, content=dict(harness=dict(kind="assistant_message",
                                                          text="The overnight backup finished at 3:12 AM. All 842 photos are safe on the NAS."))),
    ]
    if summary["name"] == "it":
        items[0]["content"]["user_message"]["text"] = "Hello it, how should I organize the archive?"
        items[1]["content"]["harness"]["text"] = (
            "Start with the date. A folder for each year and a smaller folder for each trip will give every photo a place.\n\n"
            "For example, put the lighthouse photos in 2026 / June / North Coast. Keep the original names so you can match them with the camera roll later.\n\n"
            "Keep edited copies in their own folder. That way you can try another crop without losing the original.\n\n"
            "Before you move the rest, open a few files from the backup and check their dates. "
            "A small test now will save time when you need to find a particular shot.")
    if summary == EMPTY:
        items = []
    thread = dict(id=tid, project=record_id(LOG, "project"), title="Fixture", profile="claude", model=dict(model="m"),
                  permission_mode="auto", archived=False, created_at=1, last_activity_at=1,
                  role=dict(type="standing", bot=summary["id"]), turns=[turn] if items else [], items=items, requests=[])
    return dict(kind="thread", stream=dict(id=tid, version=5, thread=thread))


async def handle(reader, writer, pin, role, bots=BOTS, private=(), legacy=False, task_flow=False):
    management_sub = worker_sub = None

    def send(**payload):
        data = json.dumps(payload).encode()
        writer.write(len(data).to_bytes(4, "big") + data)

    def proof(side):
        return hmac.digest(CODE.encode(), b"botd-pair-" + side + b":" + pin, "sha256").hex()

    try:
        while True:
            size = int.from_bytes(await reader.readexactly(4), "big")
            if size > 65536:
                break
            frame = json.loads(await reader.readexactly(size))
            body = frame.get("body", {})
            if frame["type"] == "hello":
                hello = dict(type="hello", protocol=1, log_id=LOG, server="fixture",
                             role=role, heartbeat_ms=5000, high_water=6 if task_flow and REQUEST in answered else 5)
                if "pair" in frame:
                    if not hmac.compare_digest(frame["pair"]["proof"], proof(b"client")):
                        send(type="error", code="invalid_code", message="Fixture rejected code")
                        break
                    revoked.discard(role)
                    hello["paired"] = dict(device="iphone", proof=proof(b"server"), token=TOKEN)
                elif role in revoked or frame.get("token") != TOKEN:
                    send(type="error", code="unauthenticated", message=f"token={TOKEN} botd-pair://test:7443?code={CODE} private-body")
                    break
                send(**hello)
            elif frame["type"] == "heartbeat":
                send(type="heartbeat")
            elif body.get("method") == "read_bot_settings" and role == "operator":
                send(type="error", id=frame["id"], code="unknown_method", message="Unsupported")
            elif body.get("method") in ("list_contacts", "resolve_contact"):
                if legacy:
                    send(type="error", id=frame["id"], code="unknown_method", message="Unsupported")
                else:
                    entries = bots
                    if body["method"] == "resolve_contact":
                        if role == "operator" and body["address"] == "chief@fixture":
                            await asyncio.sleep(2)
                        entries = [b for b in [*bots, *private] if body["address"] == b["name"] + "@fixture"]
                    send(type="response", id=frame["id"], body=dict(kind="contacts", entries=entries))
            elif body.get("method") == "subscribe_management":
                if not task_flow or role != "operator":
                    print("unexpected-management-inventory", flush=True)
                    break
                shell, _ = task_frames()
                management_sub = body["subscription"]
                send(type="response", id=frame["id"], body=dict(kind="subscribed", resumed=False))
                send(type="snapshot", subscription=management_sub, sequence=6 if REQUEST in answered else 5, body=shell)
            elif body.get("method") == "subscribe":
                sub, target = body["subscription"], body["target"]
                if task_flow and role == "operator" and (
                    target["kind"] == "shell" or
                    (target["kind"] == "thread" and target["thread"] == WORKER)
                ):
                    # A paired general shell omits bots, tasks and management decisions.
                    shell, worker = task_frames()
                    shell.update(bots=[], tasks=[], decisions=[])
                    if target["kind"] == "thread":
                        worker_sub = sub
                    send(type="response", id=frame["id"], body=dict(kind="subscribed", resumed=False))
                    send(type="snapshot", subscription=sub, sequence=6 if REQUEST in answered else 5,
                         body=shell if target["kind"] == "shell" else worker)
                    await writer.drain()
                    continue
                if target["kind"] != "thread":
                    print("unexpected-subscription", flush=True)
                    break
                send(type="response", id=frame["id"], body=dict(kind="subscribed", resumed=False))
                send(type="snapshot", subscription=sub, sequence=5, body=snapshot(target, [*bots, *private]))
                if target["thread"] != EMPTY["standing_thread"]:
                    thread_sub = sub
                    await asyncio.sleep(3 if target["thread"] == BOTS[1]["standing_thread"] else 0.5)
                    send(type="delta", subscription=sub, delta=dict(thread=target["thread"],
                         item=record_id(target["thread"], "update"), turn=record_id(target["thread"], "turn"),
                         channel="assistant_text", text="I checked the archive too. Every file matches the original."))
            elif body.get("method") in ("configure", "read_bot_settings", "save_bot_settings") or (role == "observer" and body.get("method") == "thread_command"):
                print("unexpected-write", flush=True)
                break
            elif task_flow and body.get("method") == "thread_command":
                # Cancelled confirmation must never send an allow. Only one exact denial is legal.
                command_id = body.get("command_id")
                try:
                    version = UUID(str(command_id)).version
                except ValueError:
                    version = None
                expected = dict(method="thread_command", thread=WORKER, command_id=command_id,
                                command=dict(type="answer_request", request=REQUEST, answer=DENIAL["answer"]))
                if (role != "operator" or frame["type"] != "request" or body != expected or version != 7
                        or management_sub is None or worker_sub is None or REQUEST in answered):
                    print("unexpected-task-write", flush=True)
                    break
                answered.add(REQUEST)
                print('accepted-worker-denial', flush=True)
                shell, _ = task_frames()
                send(type="response", id=frame["id"], body=dict(kind="outcome", result="accepted", events=1, through=6))
                send(type="event", subscription=worker_sub, previous=5, sequence=6,
                     body=dict(kind="thread", command=command_id, recorded_at=3, version=6,
                               event=dict(type="request_resolved", request=REQUEST,
                                          turn=record_id(WORKER, "turn"), resolution=DENIAL)))
                send(type="event", subscription=management_sub, previous=5, sequence=6,
                     body=dict(kind="shell", changes=[dict(kind="decision_closed", request=REQUEST),
                                                       dict(kind="task_upserted", task=shell["tasks"][0])]))
            elif body.get("method") == "thread_command" and role == "operator":
                if body["thread"] != "0190a000-0000-7000-8000-000000000011" or body["command"]["message"]["text"] != "When is the next backup?":
                    break
                # Give the native UI test time to inspect the pending send.
                await asyncio.sleep(2)
                send(type="response", id=frame["id"], body=dict(kind="outcome", result="accepted", events=1, through=6))
                send(type="delta", subscription=thread_sub, delta=dict(thread=body["thread"],
                     item=record_id(body["thread"], "receipt"), turn=record_id(body["thread"], "turn"),
                     channel="assistant_text", text="Message received"))
                await writer.drain()
                await asyncio.sleep(2)
                revoked.add(role)
                break
            elif body.get("method") == "unsubscribe":
                if body["subscription"] == management_sub:
                    management_sub = None
                if body["subscription"] == worker_sub:
                    worker_sub = None
                send(type="response", id=frame["id"], body=dict(kind="unsubscribed"))
            await writer.drain()
    except (asyncio.IncompleteReadError, ConnectionError):
        pass
    finally:
        writer.close()


async def main():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    with TemporaryDirectory() as directory:
        key, cert = [Path(directory) / name for name in ("key", "cert")]
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                        "-subj", "/CN=localhost", "-keyout", key, "-out", cert],
                       check=True, stderr=subprocess.DEVNULL)
        context.load_cert_chain(cert, key)
        pin = hashlib.sha256(ssl.PEM_cert_to_DER_cert(cert.read_text())).digest()
    server = await asyncio.start_server(lambda r, w: handle(r, w, pin, "observer"), "127.0.0.1", PORT, ssl=context)
    operator = await asyncio.start_server(lambda r, w: handle(r, w, pin, "operator", [*BOTS, EMPTY]), "127.0.0.1", 46175, ssl=context)
    other = await asyncio.start_server(lambda r, w: handle(r, w, pin, "observer", BOTS[1:]), "127.0.0.1", 46176, ssl=context)
    empty = await asyncio.start_server(lambda r, w: handle(r, w, pin, "observer", [], [dict(BOTS[0], avatar="blink")]), "127.0.0.1", 46177, ssl=context)
    old = await asyncio.start_server(lambda r, w: handle(r, w, pin, "observer", legacy=True), "127.0.0.1", 46178, ssl=context)
    tasks = await asyncio.start_server(lambda r, w: handle(r, w, pin, "operator", task_flow=True), "127.0.0.1", 46179, ssl=context)
    print(pin.hex(), flush=True)
    async with server, operator, other, empty, old, tasks:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
