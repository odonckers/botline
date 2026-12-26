# Oxi live host

Blood 0.0.22, Oxi #9 `7fad2424`, display v1 #12 `72b5cc68`, botlib `5b728f38`.
Run in this directory. The stage uses the parent session handlers and lockfile.
It extracts the pinned pure projector from Git, fetching that commit if missing.
Only the host startup changes. The standalone display callback and its older
confirmation helper are excluded.

```sh
./stage.sh fixture && python3 check.py
./stage.sh mac-fixture && python3 check.py mac-fixture
# On macOS with Xcode
./stage.sh mac
.blood/oxi-mac
```

The fixtures use a line-based C host and temporary Unix sockets. Neither ships
in the Mac build. The live transport requires a same-UID local botlib session.

## Main-thread ABI

The portable host implements [live.h](live.h). The Mac stage uses host
`56954a38` from Git or `OXI_MAC` pointing to a compatible source directory.
Its Blood adapter calls `oxi_mac_receive` with NUL-terminated JSON and
`oxi_mac_take` with a 65536-byte buffer. The mac-fixture test compiles against
that host’s actual header. Both hosts copy synchronously.
Blood presents once before each input. Poll with `{"type":"tick"}` every 40–50 ms.
Use one UTF-8 JSON object per event, at most 65536 bytes, excluding any terminator. Mac reserves one byte for NUL.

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

## Native preview package

On Apple silicon with Xcode and Blood 0.0.22 run `./package-mac.sh`.
The final line names the ad hoc signed app. Its identifier is
`sh.botd.oxi.nativepreview`. Debug attachment is disabled. No profile is needed.
The pinned #14 host loads the six #10 assets from the bundle. Set `OXI_ART`
at build time to use a local copy matching the pinned checksums.

Launch the printed app directly. In Machines enter a private local socket path
and select Browse. Choose a session, type a draft, switch machines and reopen
the original session to verify restoration. No fixture starts with the app.

`conversations` contains verified bot and plain session rows. Persist only nonempty
`key` values for device-local pin order. An unavailable row has an empty key.
Previews use a short observed message line with common sensitive patterns omitted.
Summaries stay in memory for the current route and clear on disconnect or revocation.
Use the existing scoped `bot` or `reopen` events. From a thread, Blood refreshes
Sessions and rechecks the exact destination before opening it.
Run `python3 check.py --conversations` after the fixture build.

## Captured changes

The stage adds #15 `0fa6c9f3` to display v1. Send a scoped `output` event with
string `item` for an explicit command or tool inspection. Blood uses the existing
botlib item_output request. Only the current correlated result can populate
`display.changes`. No patch paths are opened. Without an inspection the files
array is empty. The default Mac host does not yet emit this event.

```sh
./stage.sh fixture                 # includes the separate synthetic review test
python3 check.py --changes         # compiled live bridge, synthetic Unix peer
OXI_MAC=/absolute/path/to/mac ./package-mac.sh  # local Mac acceptance only
```

The override copies host.m and headers into staging. The package directory’s
`host-source.txt` records the default pin or unpinned local path and staged hashes.
