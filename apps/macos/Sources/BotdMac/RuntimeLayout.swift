import Foundation
import Darwin

// Shared with the exec helper. An existing unmarked directory is never adopted.
enum RuntimeLayout {
    static let version = "0.2.0"
    static let revision = "80ddcad2fe3bc084b0f1a50aeaae8f3da7dedb98"
    static let postgres = "17.12"
    static let identity = "botline-v1 botd-\(version) \(revision) postgres-17"
    static let root = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/Botline/Local/0.2-pg17")
    static let marker = ".botline-runtime"

    static func usable(_ root: URL) -> Bool {
        var info = stat()
        guard lstat(root.path, &info) == 0 else { return errno == ENOENT }
        guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0,
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path),
              names.contains(marker) else { return false }
        for path in [marker, "data", "state", "run", "cache", "config", "data/botd", "config/botd", "run/botd",
                     "data/botd/postgres", "data/botd/postgres/PG_VERSION"] {
            if lstat(root.appendingPathComponent(path).path, &info) == 0 {
                guard info.st_uid == getuid(), info.st_mode & S_IFMT != S_IFLNK else { return false }
            } else if errno != ENOENT { return false }
        }
        guard (try? String(contentsOf: root.appendingPathComponent(marker), encoding: .utf8)) == identity else { return false }
        guard !FileManager.default.fileExists(atPath: root.appendingPathComponent("data/botd/botd.db").path) else { return false }
        let cluster = root.appendingPathComponent("data/botd/postgres")
        if FileManager.default.fileExists(atPath: cluster.path) {
            return (try? String(contentsOf: cluster.appendingPathComponent("PG_VERSION"), encoding: .utf8)) == "17\n"
        }
        return true
    }

    static func prepare(_ root: URL) throws {
        let files = FileManager.default
        if !files.fileExists(atPath: root.path) {
            try files.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try Data(identity.utf8).write(to: root.appendingPathComponent(marker), options: .withoutOverwriting)
        }
        guard usable(root) else { throw CocoaError(.fileReadUnsupportedScheme) }
    }
}
