# Botline desktop preview

A native [Rune](https://github.com/anomalyco/rune) client for macOS, Linux and Windows. It uses botd protocol 1 on a private Unix socket or a previously paired TLS connection. No server starts automatically. The app never asks for a password or a token.

## Run

Use stable Rust with Cargo, Git and your platform's build tools. On macOS install the Xcode command line tools. On Windows use the MSVC toolchain with the Visual Studio C++ build tools. Linux needs the runtime libraries described in [Rune's platform notes](https://github.com/anomalyco/rune/blob/80827e1952eb6b82a99a475353e4c5aa7893d1e0/crates/rune/README.md). From this directory run the following commands.

```sh
cargo build --locked
cargo run --locked
```

Choose **Explore offline** for a read-only sample that never opens a connection. The sample illustrates the interface with fictional conversations. Exit the example to connect to a real host.

## Connect

Use a trusted test account and an existing botd instance. Choose **Local socket** on Linux or macOS for an absolute socket path. For example, use the resolved value of `$XDG_RUNTIME_DIR/botd/server.sock` on Linux. Shell variables and tildes are not expanded. Botline checks the 0600 socket, its 0700 parent, ownership and ancestors. The local path must remain trusted for the entire session.

For **Paired host**, enter the absolute path to an existing botd credentials TOML file, the saved alias and the TLS endpoint in the form below. Use a verified pairing. The alias selects a device token and pinned certificate. The hostname alone grants no access.

```text
/absolute/path/to/credentials.toml#nas@nas.example:7443
C:\Users\me\Botline\credentials.toml#nas@nas.example:7443
```

Use a private file on your own machine. On Windows, restrict access to your user through NTFS permissions on the local drive, including the enclosing directory. The preview checks for reparse points but does not verify your ACLs. On Unix use an owner-only regular file with no symlink components. To prefill a route, set `BOTLINE_ROUTE` to the absolute local socket or the paired string prefixed with `tls:`. You must still choose **Connect**.

Connecting as an operator requests the full management inventory. The server must support `subscribe_management` on a paired operator connection. Observers can read public contacts and their permitted conversations. They cannot send commands or request management inventory in this client. Guest accounts and pairing new devices are outside this preview.

## Work with a bot

Choose a bot tab and type in its standing conversation. Press Return or **Send** once. Use the right pane to inspect tasks and open worker threads. **Back to chat** returns to the bot's standing conversation. Each tab remembers its worker thread while the same task still owns it. Switching tabs or threads keeps unsent drafts in memory for that connection. Disconnecting clears them. With more than five bots the tabs use the sidebar.

| Action | macOS | Windows and Linux |
|---|---|---|
| Next or previous bot | Control + Tab or Control + Shift + Tab | Ctrl + Tab or Ctrl + Shift + Tab |
| Select a bot | Command + 1–9 | Ctrl + 1–9 |
| Switch tab layout | Command + B | Ctrl + B |
| Toggle tasks | Command + J | Ctrl + J |

Only an exact, unresolved one-use botd approval shared by the current thread and decision queue offers **Allow once** or **Deny**. Read the request, choose an action, then confirm it. Review other request types in botui. Worker transcripts have no message composer. After an interruption reconnect explicitly and inspect history before deciding whether to resend anything. Botline never replays a write automatically. Reopen the desired bot or thread after a reconnect.

## Verify without a display

```sh
cargo fmt --check
cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
cargo run --locked -- --scene workspace --theme light --snap light.png
cargo run --locked -- --scene workspace --theme dark --snap dark.png
cargo run --locked -- --scene workspace --theme light --script tests/sidebar.json --frames 75 --settle --snap sidebar.png
```

For the opt-in Linux restart check, build the botd candidate and put PostgreSQL 16 or newer on PATH. Run the following as a non-root user after the Cargo build. The harness creates a temporary botd profile with its own database and loopback scripted model. It drives the Rune UI, verifies the settled transcript in a fresh client and restarts the daemon with the same profile. Exactly one model request must be observed.

```sh
BOTD_BIN=/absolute/path/to/botd python3 -IB tests/daemon.py
```

Headless checks do not establish native focus, GPU rendering, real inference or cross-device handoff. The earlier macOS Swift client remains available during migration. No signed desktop installer is provided.
