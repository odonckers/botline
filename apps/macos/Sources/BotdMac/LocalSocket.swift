import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum LocalSocket {
    enum Failure: Error { case unsafe, unavailable }

    static func external(environment: [String: String], home: String) -> String {
        if let run = environment["XDG_RUNTIME_DIR"], run.hasPrefix("/") {
            return run + "/botd/server.sock"
        }
        let state = environment["XDG_STATE_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil }
            ?? home + "/.local/state"
        return state + "/botd/run/server.sock"
    }

    static func trustedAncestor(owner: uid_t, mode: mode_t) -> Bool {
        // A root-owned sticky temporary directory protects an existing
        // user-owned child from replacement by other accounts.
        (owner == getuid() || owner == 0) &&
            (mode & 0o022 == 0 || (owner == 0 && mode & 0o1000 != 0))
    }

    // Check the exact filesystem route before handing it to the SDK. The socket
    // and its containing directory must be private to the current user.
    static func checked(_ path: String) throws -> String {
        guard path.hasPrefix("/"), !path.utf8.contains(0), path.utf8.count < 104,
              !path.hasSuffix("/") else { throw Failure.unsafe }
        // Unix separators are bytes, even beside a combining character.
        let parts = path.utf8.split(separator: 47).map { String(decoding: $0, as: UTF8.self) }
        guard parts.count >= 2, !parts.contains(".."), !parts.contains(".") else { throw Failure.unsafe }
        let uid = getuid()
        var prefix = ""
        for (index, part) in parts.enumerated() {
            prefix += "/" + part
            var info = stat()
            guard lstat(prefix, &info) == 0 else {
                throw errno == ENOENT ? Failure.unavailable : Failure.unsafe
            }
            #if canImport(Darwin)
            // Keep the short spelling for sockaddr_un. Only accept the system's
            // root-owned aliases, and inspect their actual directory chain too.
            if index == 0, info.st_mode & S_IFMT == S_IFLNK, info.st_uid == 0,
               part == "tmp" || part == "var" {
                let target = try? FileManager.default.destinationOfSymbolicLink(atPath: prefix)
                guard target == "private" + prefix || target == "/private" + prefix,
                      lstat("/private", &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                      info.st_uid == 0, info.st_mode & 0o022 == 0 else { throw Failure.unsafe }
                prefix = "/private" + prefix
                guard lstat(prefix, &info) == 0 else { throw Failure.unsafe }
            }
            #endif
            let last = index == parts.count - 1
            let kind = last ? S_IFSOCK : S_IFDIR
            guard info.st_mode & S_IFMT == kind else { throw Failure.unsafe }
            if index >= parts.count - 2 {
                guard info.st_uid == uid, info.st_mode & 0o777 == (last ? 0o600 : 0o700) else {
                    throw Failure.unsafe
                }
            } else if !trustedAncestor(owner: info.st_uid, mode: info.st_mode) {
                throw Failure.unsafe
            }
        }
        return path
    }
}
