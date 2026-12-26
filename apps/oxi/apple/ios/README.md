# Oxi iPhone Simulator

Read-only synthetic data. No pairing, live commands or grants. Blood 0.0.22, Apple silicon, full Xcode and an installed iOS runtime with iPhone 17 support.

```sh
./test-abi.sh
./simulator.sh com.apple.CoreSimulator.SimRuntime.iOS-26-5
```

Use `com.apple.CoreSimulator.SimRuntime.iOS-27-1` for 27.1. Omit the argument to build only. Set `OXI_DEVICE` to another compatible iPhone device type. The script creates and deletes one simulator. Its appearance and text-size changes are confined to that device. Find screenshots next to the app under `.build/`.

`oxi_snapshot` calls `oxi_display_utf8` synchronously. Copy the string before returning. `oxi_route` selects the initial stack and `oxi_mount` borrows a main-thread controller. Blood defines the rows and destinations. UIKit supplies the navigation stack, table, dynamic text, image sampling and lifecycle.

The build uses `../shared/display.blood` or the file named by `OXI_DISPLAY`. Otherwise it stages the projector from #12 at `72b5cc6`. Empty startup hides history. The simulator uses a separately pinned synthetic observer. The event contract probe runs only in tests and has no transport. The art comes from `../art` or the pinned public Highlands commit. Only the preview animates the beacon.

The ABI probe also runs on Linux x86-64 with Clang 19. On the simulator the launch check compares row order to the copied projection, checks accessibility labels and minimum row heights, then captures the conversation, machine browser, activity, request, empty state and beacon endpoint. Check VoiceOver, motion changes and back navigation on the simulator separately.

The simulator stages the pinned #13 conversation types and preview/key helpers from df0a2fce. Long press a contact to pin or unpin it. Only ordered opaque keys enter device preferences. The second demo machine is offline. Selection is local and dispatches no live events.

Tap the file summary to inspect the unified demo patch. No host files are read. The simulator script captures machines, chat and changes in light, dark and accessibility sizes. For interactive checks, build without a runtime argument and install the resulting app on a disposable simulator.
