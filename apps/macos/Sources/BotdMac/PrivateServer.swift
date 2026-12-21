import Foundation
import BotdClient

@MainActor
final class PrivateServer {
    let home: String
    let process = Process()

    init(_ executable: URL) throws {
        var template = Array("/tmp/botd-mac-XXXXXX".utf8CString)
        guard let folder = mkdtemp(&template) else { throw CocoaError(.fileWriteUnknown) }
        home = String(cString: folder)
        do {
            var environment = ["HOME": home, "TMPDIR": home,
                               "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", "LANG": "en_US.UTF-8"]
            for key in ["CONFIG_HOME", "DATA_HOME", "STATE_HOME", "CACHE_HOME", "RUNTIME_DIR"] {
                let path = home + "/" + key
                try FileManager.default.createDirectory(atPath: path + "/botd", withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                environment["XDG_" + key] = path
            }
            try "[memory]\nserver = \"off\"\n".write(toFile: home + "/CONFIG_HOME/botd/config.toml",
                                                     atomically: true, encoding: .utf8)
            process.executableURL = executable
            process.arguments = ["serve"]
            process.environment = environment
            process.currentDirectoryURL = URL(fileURLWithPath: home)
            process.standardInput = FileHandle.nullDevice
            try process.run()
        } catch {
            try? FileManager.default.removeItem(atPath: home)
            throw error
        }
    }

    func ready() async throws -> Client {
        let socket = home + "/RUNTIME_DIR/botd/server.sock"
        for _ in 0..<300 {
            guard process.isRunning else { throw BotdError(.closed, "botd serve exited (\(process.terminationStatus)). Check the executable and PostgreSQL 16+.") }
            if FileManager.default.fileExists(atPath: socket) {
                return try await Client.connect(socketPath: LocalSocket.checked(socket))
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw BotdError(.unreachable, "botd did not open its socket in 30 seconds.")
    }

    func stop() {
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        try? FileManager.default.removeItem(atPath: home)
    }
}
