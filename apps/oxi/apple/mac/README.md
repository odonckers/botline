# Oxi Mac host

Use Blood 0.0.22 and Xcode on Apple silicon. Run from this directory.

## Native host

Compile `host.m` with ARC, AppKit and QuartzCore. The Blood owner calls
`oxi_mac_receive` on the main thread with a NUL-terminated UTF-8 snapshot,
then `oxi_mac_take` with a 65536-byte buffer. Consume the returned byte count.
Stop on zero or UINT64_MAX. An idle tick wakes the loop after 50 ms.

The host echoes the rendered binding, route, selection and epoch. Only
`display.actions` supplies approval controls. Blood validates decisions and
owns the connection. Only opaque verified pin keys persist locally.

⌘K opens Machines. Click or press Return to open a conversation. Use the
context menu or ⌥⌘P to pin. ⇧⌘D opens Changes. Inspect output requests the
selected tool's captured evidence. Opening the panel alone sends nothing.

The sidebar is flat at rest. Cursor pixels fade in 420 ms. Reduce Motion,
Reduce Transparency and Increase Contrast disable the effect.

## Local checks

Use fresh output directories. Set `LIVE` to the absolute path of
`apps/oxi/apple/live` at `c3ac1cc5`. Run `./stage.sh fixture` there once.
The checkout needs art commit `86396351` or an absolute `OXI_ART` directory.

- `./check-events.sh` checks pin storage, peer replacement and intent encoding.
- `./qa-snapshots.sh "$LIVE" "$PWD/frames"` captures the synthetic renderer and checks recovery, approvals and divider retention.
- `OXI_SIDEBAR_QA=A ./qa-snapshots.sh "$LIVE" "$PWD/rail"` captures light and dark short and busy lists, the welcome view, motion frames and reduced-motion samples. The non-key timer probe invokes the registered tracking owner with a local event.
- `OXI_SIDEBAR_QA=app ./qa-snapshots.sh "$LIVE" "$PWD/key"` builds, ad-hoc signs, verifies and opens **Oxi Sidebar QA** (`sh.botd.oxi.sidebarqa`). It loads a bundled short-list snapshot after the fixture exits. Inputs never go to a daemon.

The signed app saves key-window focus comparisons and `events.log` in a
fresh `key-*` folder beside the app. It posts one local mouse-moved event
through AppKit. Move the pointer over open sidebar space to check physical
tracking, pause for a second, then close the window for final counts.
Check `keyFocus=1`, `windowTracked` above zero and `idleExtra=0`.
The app records only its own views and event diagnostics.

## Standalone previews

`./run.sh --light` and `./run.sh --dark --empty` use synthetic data.
`./snapshot.sh "$PWD/preview"` and `./snapshot-diff.sh "$PWD/diff"` export
the app's own views. Artwork defaults to `../art`.
