# Oxi local Mac preview

On Apple silicon with Xcode and Blood 0.0.22, run `./package-mac.sh` here.
Open the ad hoc signed `Oxi.app` printed on the last line. It starts disconnected.

1. Run `botd status` for your running local daemon. Copy its absolute Unix socket path.
2. Click **Choose Machine…** (⌘K), paste the path and click **Browse**.
   If Browse fails, correct the path and retry. Open a conversation.
   Use only a trusted socket. Oxi checks the peer’s user ID. There is no remote pairing.
3. Choose **Inspect output** on a command or tool, then ⇧⌘D for Changes.
   Opening Changes alone requests nothing. Only the current captured unified diff
   is shown. An empty view can mean pending or unavailable. Oxi never opens patch paths.

Review the action and consequence before confirming. Unscoped decisions are read-only.
An uncertain reply blocks switching and writes. Oxi never retries automatically.

## Build and checks

The package uses `sh.botd.oxi.nativepreview`, #10 art and #14 host `c78007b7`.
The default build fetches missing pins from Git. For local testing only, set
`OXI_MAC` to a compatible source directory. `host-source.txt` beside the app
records the pin or unpinned path and staged hashes. Fixtures stay outside the app.

```sh
./stage.sh fixture && python3 check.py
python3 check.py --conversations
python3 check.py --changes
./stage.sh mac-fixture && python3 check.py mac-fixture
```

## Main-thread ABI

The portable host implements [live.h](live.h). The Mac stage uses host
`c78007b7` from Git or `OXI_MAC` pointing to a compatible source directory.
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
| output | item (committed command or tool ID) |
| draft, send | text (send must match the accepted draft) |
| choose | request, option from display.actions |
| confirm, back | request, option, review from the active confirmation |
| disconnect, reconnect | none |

`conversations` contains verified bot and plain session rows. Persist only nonempty
`key` values for device-local pin order. An unavailable row has an empty key.
Previews use a short observed message line with common sensitive patterns omitted.
Summaries stay in memory for the current route and clear on disconnect or revocation.
Use the existing scoped `bot` or `reopen` events. From a thread, Blood refreshes
Sessions and rechecks the exact destination before opening it.
