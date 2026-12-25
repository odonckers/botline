# Oxi live host

Blood 0.0.22, Oxi #9 `7fad2424`, display v1 #12 `72b5cc68`, botlib `5b728f38`.
Run in this directory. The stage uses the parent session handlers and lockfile.
It extracts the pinned pure projector from Git, fetching that commit if missing.
Only the host startup changes. The standalone display callback and its older
confirmation helper are excluded.

```sh
./stage.sh fixture && python3 check.py
# On macOS with the live AppKit adapter in ../mac (or set OXI_MAC)
./stage.sh mac
.blood/oxi-mac
```

The fixture uses a line-based C host and temporary Unix sockets. Neither ships
in the Mac build. The live transport requires a same-UID local botlib session.

## Main-thread ABI

Implement both functions in [live.h](live.h). Copy the JSON synchronously.
Blood presents once before each input. Poll with `{"type":"tick"}` every 40 ms.
Use one UTF-8 JSON object per event, at most 65536 bytes, without a terminator.

Snapshot strings are `binding route selection epoch review request option draft status`.
`online` and `catalog` are booleans. `display` is the v1 object.
Every non-tick event echoes the rendered `binding route selection epoch` strings
unchanged, including the empty initial route. Never parse counters as numbers or
retarget queued events to a newer snapshot.

| type | Additional string fields |
| --- | --- |
| browse | path (absolute destination socket) |
| bot | id (catalog UUID) |
| reopen | thread (catalog session ID) |
| draft, send | text (send must match the accepted draft) |
| choose | request, option from display.actions |
| confirm, back | request, option, review from the active confirmation |
| disconnect, reconnect | none |

Only show controls for projected actions. Keep their details and consequence
visible through explicit confirmation. Unscoped decisions remain read-only.
An uncertain reply blocks switching and writes. No automatic retry.
