# Captured unified diffs

Stage changes.blood beside display.blood. Add a Changes field to the snapshot and
assign `changes(v.items, captures)` only inside the verified scope. Supply a
`Vec<botlib.client.Output>` of already authorized, distinct captures in display
order from that same machine, peer, route, thread and epoch. Clear on scope change.
IDs alone cannot authenticate captures. The projector performs no I/O.

Only ready command or non-error tool results with string output and one matching
item of the same kind qualify. Item text, chat, structured tool output and binary
patches are ignored. Paths are display labels. Counts cover displayed lines.
The truncated flag signals incomplete hunks or limits of 32 captures, 64 KiB
aggregate patch input, 32 file sections or 1,000 rows including hunk headers.

Blood 0.0.22 standalone test from this directory

```sh
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/changes.XXXXXXXX")
cp package.blood package.lock changes.blood test/changes_tests.blood "$stage/"
(cd "$stage" && blood pkg fetch --frozen && blood test --engine native -k changes)
```

For TEST only, stage the fixture helpers from test/changes_tests.blood and call
`changes([patch_item("command")], [patch_output("command", patch_example())])`.
Keep those helpers out of live builds.
