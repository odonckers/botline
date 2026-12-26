# Oxi Mac host

Use Blood 0.0.22 and Xcode on Apple silicon. Run from this directory.

- `./run.sh --light` or `./run.sh --dark --empty` launches the synthetic window. No transport or decisions. Artwork defaults to `../art` from Oxi #10. Override with an absolute `OXI_ART`.
- `./snapshot.sh "$PWD/.build/review-1"` writes six new PNGs (regular, compact and empty in both appearances) of the app’s own view hierarchy. Use an unused directory. AppKit vibrancy may differ on screen. `capture.sh` is a separate window-only Screen Recording check.
- `./check-events.sh` exercises offline pin storage, peer replacement and the native JSON encoder. `blood test --engine native` checks the Blood boundary.
- `./projector.sh` stages #12 at `72b5cc6` with its matching review.blood and pinned botlib. Set `OXI_SHARED` to that checkout’s absolute `apps/oxi/apple/shared` path. This starts unverified and read-only.

## Live adapter

Compile `host.m` with ARC, AppKit and QuartzCore. Use `mac-host.h` on the main thread in a separate process from the preview. The Blood owner calls `oxi_mac_receive` with one NUL-terminated UTF-8 snapshot and `oxi_mac_take` with a 65536-byte buffer. Consume exactly the returned byte count. Stop on zero or UINT64_MAX. A tick wakes the Blood loop after 50 ms. The adapter owns no socket and never selects an approval option by default.

The snapshot envelope carries the owner’s binding, route, selection, epoch, request, option, review and nested display v1. A top-level draft may restore the editor. Decisions require entries in display.actions. Only Blood can validate current authority and send a command.

Click or press Return to open a conversation. Use the context menu or ⌥⌘P to pin or unpin. ⌘K opens Machines. Only opaque verified Blood keys persist. The preview uses separate in-memory pins.

Run `./snapshot-diff.sh "$PWD/.build/diff-review"` for separate light and dark synthetic chat and patch PNGs. ⇧⌘D opens Changes. Unified, split, wrap and file disclosure operate on the supplied lines. Only verified live display.changes is shown outside the fixture. No file access, shell or Git queries. Turn and repository scopes, whitespace filtering, category metadata and session creation are unavailable in this projection.

With #13 at 7db5405e, choose **Inspect output** on a committed command or tool to request captured evidence. Opening Changes alone sends nothing. “Requested” records the local request only. An empty projection cannot distinguish a pending reply from a missing patch. Select **Show diff** to reveal a file. The bridge has no new-thread event.

For live-renderer QA, build `./stage.sh fixture` in #13's `apps/oxi/apple/live` once. With c436bb06 available in that checkout, run `./qa-snapshots.sh "$LIVE" "$PWD/qa-round"` here, where LIVE is that directory. The separate test executable replays synthetic Blood frames through `oxi_mac_receive` and exports its own AppKit view in both appearances. Empty is the disconnected startup state. Request, review, changes and split use the temporary QA peer. No command is confirmed.
