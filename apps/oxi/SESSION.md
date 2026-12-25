# Oxi session state

Blood 0.0.22, botlib 5b728f38. Run from `apps/oxi`.

```sh
blood pkg fetch
blood check
blood test --engine native
blood build oxi.check.main --dev -o .blood/session-check
.blood/session-check --check-session
```

The check uses a temporary Unix socket, the app event handler and the Blood scene. It verifies confirmation, one denial and revocation without opening a window.

- Read `draft(s)` and dispatch `.Draft(selection, epoch, text)` through `on`. Capture both values when rendering the field. Drafts stay in memory by socket path, server, log ID, role and thread. An empty edit or a submitted send removes only that draft.
- Keep one botlib session per route until shutdown. Only the selected socket is connected. A changed daemon identity requires a fresh app session.
- Build a review with `offered` from a live pending choice. Show the original details and selected consequence through confirmation. Dispatch `.Choose` then `.Confirm` with the same review. A thread decision has no turn. A harness approval requires a running, uninterrupted turn.
- A lost command reply blocks writes and switching. Never replay an uncertain command.
