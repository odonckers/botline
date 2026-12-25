# Oxi iPhone Simulator smoke

Use Blood 0.0.22, Apple silicon, full Xcode and an installed iOS 26.5 or 27.1 runtime with iPhone 17 support. From this directory run

```sh
./simulator.sh com.apple.CoreSimulator.SimRuntime.iOS-26-5
```

Use `com.apple.CoreSimulator.SimRuntime.iOS-27-1` for 27.1. Omit the argument to build only. The script creates and deletes its own simulator. It leaves the archive, header, app and screenshot together under `.build/`.

`archive.sh` stages the desktop review guard beside the Blood entry. The SDK host lends a controller and text view to `oxi_mount` on the main thread. Blood feeds a synthetic request through botlib, checks stale selection rejection and reads back the native title and text. The active scene writes a marker only after a successful mount. No socket, account, live approval or device provisioning is involved.
