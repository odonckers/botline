<a id="botline"></a>

# Oxi

Use Oxi to read a botd conversation on your Mac. To try the interface without an account or a running daemon, render three sample screens from the [Blood package](apps/oxi).

## Preview Oxi on a Mac

Use an Apple silicon Mac with macOS 14 or later, Git, Apple command line tools and Blood 0.0.22 on your PATH. The build script checks this exact compiler version. From a clean checkout, run each command after the previous one succeeds.

```sh
cd apps/oxi
sh review-mac.sh
sh build-mac.sh
```

The review runs native tests against a synthetic peer and prints a directory containing `offline.png`, `review.png` and `revoked.png`. The refused connection in the first image is intentional. The tests check that only a confirmed denial is sent and that revocation stops further writes.

The build prints the path to an ad hoc signed `Oxi.app` under `.blood`. Open that bundle in Finder. You should see **Disconnected** and **Connect to botd**. This is a local development build. It installs no service.

If the build exits immediately, check that `uname -sm` prints `Darwin arm64` and check `blood -V`. Both scripts fetch dependencies and compare `package.lock` with its starting contents. If the comparison fails, inspect the diff and retry from a clean checkout with the required compiler.

Next, [open a local conversation](#open-a-local-conversation) or [troubleshoot a connection](#recover-a-connection).

## Open a local conversation

1. Start with a trusted local botd running under your user ID. Enter its absolute Unix socket path in **Local socket**.
2. Enter the **Bot name**, or choose **Use thread ID** and enter an existing thread ID. Choose **Connect**.
3. Wait for **Connected**. Check the server and conversation title. Open **Activity** to verify the thread ID, sequence and role, then choose **Conversation** to return.

To find a conversation without an ID, choose **Browse bots and sessions** after entering the socket path. Choose a bot or an available session. **Sessions** returns to the list when no command is pending or uncertain.

To start a session, select a project under **New session**, enter a title, profile and model, then choose **Create session**. Check the approval status before trying again.

When the message field is available to an operator, use **Send** or Command-Return once. For a pending decision, inspect the action in **Activity**, select an option and confirm it. **Go back** cancels the selection.

### Recover a connection

- **Cannot verify local socket** — Check that the daemon is listening at the absolute path and that its effective user ID matches yours. Oxi checks the connected peer. Keep the socket directory private.
- **Connection closed** or **Write failed** — Check the original host, then choose **Reconnect**. Review history before repeating any action.
- **Verify command** — Writes are paused. Check the displayed command ID on the original host before taking further action. Do not resend a command with an uncertain outcome.

The read-only [thread probe](apps/oxi/probe.blood) takes a socket path and thread ID for the disposable Hudson fixture. It requires an operator session titled `Hudson` and checks that reopening preserves the sequence and shows the send control. It cannot diagnose arbitrary conversations.

## Apple clients

The Mac package above uses [botlib](https://github.com/odonckers/botlib). The Blood iOS host is still under development. The [iOS Simulator checks](#ios-simulator) exercise the separate Swift app. For offline exploration or paired TLS connections on macOS, Linux or Windows, see the [Oxi desktop preview](apps/desktop/README.md). See [botd clients](https://botd.sh/clients) for client choices and [protocols](https://botd.sh/protocols) for the open interfaces.

## macOS and shared UI

The Swift targets use the shared UI package and the `BotdClient` Swift product. Use Xcode 16.4 or later with SwiftPM. [Test the UI package](apps/shared/BotlineUI/README.md), then return to the repository root to check the separate Swift Mac target and build `BotdMac`.

```sh
swift test --package-path apps/macos --skip testLifecycle
swift build --package-path apps/macos -c release
```

The skipped lifecycle test requires a separate runtime with PostgreSQL and botd. The Swift app includes preview and debug code. Runtime packaging, service installation and embedded route probes are outside this build.

For an existing server, the Swift app uses an absolute `XDG_RUNTIME_DIR` or falls back to `XDG_STATE_HOME` (default `~/.local/state`). It checks the socket (0600), parent (0700), ownership and ancestor permissions before connecting. Use direct paths without symlinks except the standard macOS `/tmp` and `/var` aliases. Keep the path trusted throughout the session. These checks do not authenticate the peer or repeat on automatic SDK reconnects.

## iOS Simulator

For the Swift app, boot one disposable iPhone simulator. Install XcodeGen and Python 3. Start at the repository root. Run the shell natively on the Mac so the app, SDK objects and fixture executables all match the simulator architecture. If several are running, replace `booted` with the simulator UDID.

```sh
(
  set -e
  cd apps/ios
  xcodegen generate
  mkdir -p .build
  export TMPDIR="$(mktemp -d)"
  for config in Release Debug; do
    xcodebuild -project Botd.xcodeproj -scheme Botd -configuration "$config" \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath "$TMPDIR/botd-ios-derived" \
      ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO build
  done
  bash Fixture/simulator-checks.sh booted
)
```

Both builds must succeed before the checks can link the Debug SDK object. The checks exercise contacts, task selection, worker ownership, approval eligibility, fields and icons. Leave the optional route probe disabled. Its adapter and the real-daemon harness are outside this repository. These checks cover neither device signing nor live pairing.

## Viewing tasks on iOS

In the Swift app, open a live operator conversation and tap Tasks. Tasks needing attention appear first. Select a task, then a worker thread to read its live transcript. Return to the standing conversation to send messages. If the connection goes stale, reconnect and reopen Tasks. Observer contacts have no Tasks control.

For a pending one-use approval, review the action and full summary in the worker thread. Choose Allow once or Deny, then confirm or cancel. Oxi checks the live task, worker, running turn and decision queue again before sending a single answer. If the outcome is unclear, inspect it in botui before taking any further action. Oxi never automatically retries an approval. Use botui for requests without these controls.

Opening Tasks requests the host’s full operator inventory through the explicit management subscription. This requires a daemon with `subscribe_management` support. Older hosts may return Tasks unavailable. The screen filters by bot and checks worker ownership before displaying messages. The server must enforce access to every subscription. Only use this feature with an account authorized to read that inventory.

### Replay the operator and observer checks

Use a disposable checkout with OpenSSL and a fresh booted simulator. From `apps/ios`, set `UDID` to its identifier. The runner starts a synthetic loopback server, writes a temporary test pin and clears it on exit. Expect two passing tests, zero skips and exactly one worker denial accepted by the fixture.

```sh
BOTLINE_FOCUSED_UI=1 bash Fixture/test.sh "platform=iOS Simulator,id=${UDID:?}" \
  -only-testing:BotdUITests/ContactsUITests/testOperatorOpensOnlyTheSelectedBotsWorker \
  -only-testing:BotdUITests/ContactsUITests/testPairedHostsSurviveRelaunchAndRouteToTheirOwnThreads
```

## License

Oxi is licensed under the [MIT License](LICENSE). See [upstream notices](NOTICE.md) for the botd mark and test fixtures.
