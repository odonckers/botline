"""Check the copied UTF-8 payload after the Blood entry has returned."""
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    display = json.load(stream)
assert display["v"] == 1
assert display["verified"] is False
assert display["writable"] is False
assert display["actions"] == []
assert [item["id"] for item in display["items"]] == ["first", "reply", "tag", "tests"]
assert display["pending"][0]["id"] == "read"
print("PASS — read-only display ABI")
