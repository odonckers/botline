<a id="botline-desktop-preview"></a>

# Oxi desktop preview

Choose **Explore offline** to read fictional conversations without contacting a host. This separate Rune preview runs on macOS, Linux and Windows. For the [Oxi Mac app](../../README.md#preview-oxi-on-a-mac), use the Blood package.

## Run

Use stable Rust with Cargo, Git and your platform's build tools. On macOS install the Xcode command line tools. On Windows use the MSVC toolchain with the Visual Studio C++ build tools. Linux needs the runtime libraries described in [Rune's platform notes](https://github.com/anomalyco/rune/blob/80827e1952eb6b82a99a475353e4c5aa7893d1e0/crates/rune/README.md). From `apps/desktop`, run the following commands.

```sh
cargo build --locked
cargo run --locked
```

In the window titled **Botline**, choose **Explore offline**. Exit the read-only sample to return to the connection screen.

## Connect

Use a trusted test host running botd protocol 1. The preview starts no server and never asks for a password or token. Choose a local socket, [pair a device](#pair-a-device) or [use file credentials](#use-existing-file-credentials).

Connecting as an operator requests the full management inventory. For a paired operator, use the source daemon. The published bundle rejects `subscribe_management` with `unknown_method`. This desktop preview uses the regular shell subscription on a local socket. Observers can read public contacts and their permitted conversations. They cannot send commands or request management inventory in this client. Guest accounts are unsupported. Use only invitations issued for the supported roles.

Choose **Local socket** on Linux or macOS for an absolute socket path. Use the [socket path reported by your local client](../../README.md#open-a-local-conversation). Shell variables and tildes are not expanded. Oxi checks the 0600 socket, its 0700 parent, ownership and ancestors. The local path must remain trusted for the entire session.

### Pair a device

1. Ask the host owner for a private, one-use observer or operator invitation. The owner needs a TCP listener and can use the [source pairing command](https://botd.sh/commands#botd-pair) to issue an invitation. Ask for the `uri` privately. Do not share the invitation in chat, logs, screenshots or bug reports. Prefer an observer for read-only work.
2. Choose **Pair device**, paste the complete `botd-pair://` link in the masked field and choose **Review**. Do not put the invitation in an environment variable or a command line. Clear the clipboard after pasting. Oxi requires a certificate fingerprint. Verify the full address, port and SHA-256 fingerprint with the owner over a trusted channel. The optional display name is ignored.
3. Choose **Cancel** to discard the invitation without contacting the host, or **Pair and save** to use it. Keep the window open. Oxi checks the certificate and the host's pairing response, then stores the issued credential in macOS Keychain, Windows Credential Manager or Linux Secret Service. Unlock the system store if prompted. There is no automatic fallback to a file. Rune headless mode uses process memory.
4. Check the granted role, then press **Connect**. To return later, choose **Saved host** and enter the same host and port. Oxi checks the pinned certificate, server name, log identity and role on reconnect. Treat any unexpected change as a reason to stop and consult the host owner.

Use one account per address. Avoid simultaneous pairing attempts. Oxi refuses an existing entry. If pairing is interrupted or saving fails, the code may have been used. Have the owner check `botd devices` and revoke any unwanted device before trying a new invitation. Revocation on the host is separate from removing a saved entry using the operating system's credential manager. The service name is `com.botline.desktop.paired.v1`. Never remove a credential until you have verified which account it belongs to.

### Use existing file credentials

For **File**, enter the absolute path to an existing botd credentials TOML file, the saved alias and the TLS endpoint in the form below. Use a verified pairing. The alias selects a device token and pinned certificate. The hostname alone grants no access.

```text
/absolute/path/to/credentials.toml#nas@nas.example:7443
C:\Users\me\Oxi\credentials.toml#nas@nas.example:7443
```

Use a private file on your own machine. On Windows, restrict access to your user through NTFS permissions on the local drive, including the enclosing directory. The preview checks for reparse points but does not verify your ACLs. On Unix use an owner-only regular file with no symlink components. To prefill a route, set `BOTLINE_ROUTE` to the absolute local socket or the paired string prefixed with `tls:`. You must still choose **Connect**.

## Work with a bot

As an operator, choose a bot tab and type in its standing conversation. Press Return or **Send** once. Use the right pane to inspect tasks and open worker threads. **Back to chat** returns to the bot's standing conversation. Each tab remembers its worker thread while the same task still owns it. Switching tabs or threads keeps unsent drafts in memory for that connection. Disconnecting clears them. Look in the sidebar when the tabs move there.

| Action | macOS | Windows and Linux |
|---|---|---|
| Next or previous bot | Control + Tab or Control + Shift + Tab | Ctrl + Tab or Ctrl + Shift + Tab |
| Select a bot | Command + 1–9 | Ctrl + 1–9 |
| Switch tab layout | Command + B | Ctrl + B |
| Toggle tasks | Command + J | Ctrl + J |

Only an exact, unresolved one-use botd approval shared by the current thread and decision queue offers **Allow once** or **Deny**. Read the request, choose an action, then confirm it. Review other request types in botui. Worker transcripts have no message composer.

### Recover after a disconnect

After an interruption, choose **Reconnect** to return to the current bot or worker. Oxi checks the route, credential, server, role, history and latest task ownership before reopening the thread. It loads fresh messages and decisions. A pending confirmation is discarded. Inspect history before deciding whether to resend anything. Oxi never replays a write automatically.

If the host changed or the thread is unavailable, choose **Change host** and check the connection before selecting a bot again. **Disconnect**, **Change host** and quitting the app forget the last location. Unsent drafts are cleared on any connection loss.

## Verify without a display

From `apps/desktop`, run the tests and render the workspace and sidebar to PNG files.

```sh
cargo fmt --check
cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
cargo run --locked -- --scene workspace --theme light --snap light.png
cargo run --locked -- --scene workspace --theme dark --snap dark.png
cargo run --locked -- --scene workspace --theme light --script tests/sidebar.json --frames 75 --settle --snap sidebar.png
```

For the opt-in Linux restart check, build botd and put PostgreSQL 16 or newer on PATH. After the Cargo build, run as a non-root user with the absolute path of the botd executable in `BOTD_BIN`. The harness creates a temporary botd profile with its own database and loopback scripted model. It drives the Rune UI, verifies the settled transcript in a fresh client and restarts the daemon with the same profile. Exactly one model request must be observed.

```sh
BOTD_BIN="${BOTD_BIN:?}" python3 -IB tests/daemon.py
```

With the same prerequisites, use a fresh disposable loopback daemon to check pairing. The test rejects a wrong pin before using the same invitation, pairs both roles separately, restores the same thread after restart and checks disconnection and refusal after revocation. It uses a memory store and makes no model requests.

```sh
BOTD_BIN="${BOTD_BIN:?}" python3 -IB tests/pair.py
```

Headless checks do not establish native focus, GPU rendering, real inference or cross-device handoff. No signed desktop installer is provided.
