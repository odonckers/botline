"""Check the copied UTF-8 payload after the Blood entry has returned."""
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    initial, display = map(json.loads, stream)
assert initial["v"] == 1 and initial["verified"] is False
assert initial["items"] == initial["actions"] == []
assert display["v"] == 1
assert display["verified"] is True and display["role"] == "observer"
assert display["selection"] == "9007199254740993"
assert display["route"] == "fixture://studio/🌲"
assert all(type(display[key]) is str for key in ("epoch", "sequence", "version"))
assert display["writable"] is False
assert display["actions"] == []
assert [item["id"] for item in display["items"]] == ["first", "reply", "tag", "tests"]
assert display["pending"][0]["id"] == "read"
print("PASS — read-only display ABI")
