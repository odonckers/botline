# botline
Botline is a client for botd. The [Rune desktop preview](apps/desktop/README.md) targets macOS, Linux and Windows. It supports device pairing and saved hosts, with headless interaction tests and Linux restart and revocation checks. iOS continues to use SwiftUI and UIKit.

## Apple clients

The apps share the BotlineUI Swift package and use the BotdClient product from [botd-sdk](https://github.com/odonckers/botd-sdk). The minimum targets are macOS 14 and iOS 17. Use an Apple silicon Mac with Xcode, XcodeGen, Git and SwiftPM. Run these commands from a clean checkout.

## macOS and shared UI

```sh
swift test --package-path apps/shared/BotlineUI
swift test --package-path apps/macos --skip testLifecycle
swift build --package-path apps/macos -c release
```

The lifecycle test requires a separate runtime prototype with PostgreSQL and botd. This source includes preview and debug code. It does not include runtime packaging, service installation or embedded route probes. Use only trusted local servers. The existing-server route uses an absolute `XDG_RUNTIME_DIR` or falls back to `XDG_STATE_HOME` (default `~/.local/state`). Before opening a local connection the app checks the socket (0600), its directory (0700), ownership and ancestor permissions. Use direct paths without symlinks except the standard macOS `/tmp` and `/var` aliases. Keep the path trusted for the session. These checks do not authenticate the peer or run again on automatic SDK reconnects.

## iOS Simulator

Use a booted disposable arm64 iPhone simulator for the standalone checks. Pass its UDID instead of booted if more than one is running.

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
      ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
  done
  bash Fixture/simulator-checks.sh booted
)
```

Optional XCUITest replay on a fresh simulator only uses Python 3, OpenSSL and a loopback synthetic server. Run `bash Fixture/test.sh 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.1'` from apps/ios in a disposable copy. The runner writes an ephemeral test pin and clears it on exit. Keep generated projects, test data and build products out of review. No device or signed distribution validation.

Leave the optional route probe disabled. Its adapter and the separate real-daemon test harness are outside this repository. The simulator checks do not establish device signing, live pairing or provider readiness.

## License

Botline is licensed under the [MIT License](LICENSE). See [upstream notices](NOTICE.md) for the botd mark and test fixtures.
