# Oxi Apple display v1

Blood 0.0.22 with botlib 5b728f38171bedb7a7a38d5408e177248924e066.
Run `./check.sh` for native tests and linked callback checks. On Apple silicon with Xcode run
`./check.sh macos-arm64 ios-sim-arm64 ios-arm64` to also build production archives and headers.

## Host boundary

Stage only `display.blood` beside `../../review.blood` and the host Blood entry in namespace `oxi`.
Allow `oxi_display_initial` and `oxi_display_utf8` in the package FFI symbols.
Implement `void oxi_display_utf8(const char *json)` once per app. Copy the UTF-8 string
before returning. Serialize publication on the UI thread and avoid reentry.
Check the exported bool and `blood_last_trap_code()`. Failure must disable actions.
`oxi_display_initial()` publishes an empty, unverified view. For live updates the Blood
export root calls `provide { DisplayHost } { publish_display(c, scope) }`.
The pure projection is `display(c, scope) -> str`.

`DisplaySnapshot` defines the JSON keys. Require numeric `v == 1`. Selection, epoch,
sequence and version are decimal strings. Keep identifiers opaque. Render all items in
order, with streaming separate. Join only by scoped IDs. No task parent or memory
facts are inferred. Keep pending details intact. Only resolved events report answers.
An answer does not establish execution or turn outcome.

## Authority

Blood owns the current client and DisplayScope. Use trusted machine and peer IDs,
the actual route, pinned server and log ID, bot, task and thread. For direct opens
botlib has no route, so the transport owner must bind it. Rotate nonzero selection
on every switch or trust change. Refresh epoch from the client for each projection.
Cache drafts by machine, peer, route, server log, bot, task and thread, never title.

`writable` gates composing. Only `actions` permits decision controls. Leave it empty
unless trusted Blood policy can substantiate the exact choice, scope and consequences.
Build DisplayAction from the matching pending payload, label, IDs, agent flag,
consequence and `display_binding(c, scope)`. Never reconstruct authority from host JSON.
Keep the selected action in Blood through review. Back discards it without sending.
On explicit confirmation call `display_confirm(mut c, currentScope, savedAction, freshCommand)`
once. Discard the review and send only nonempty bytes. Unknown outcomes block writes
until original-host reconciliation. Test fixtures and their export live only in the test stage.
