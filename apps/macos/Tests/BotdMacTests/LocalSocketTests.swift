import Foundation
import XCTest
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
@testable import BotdMac

final class LocalSocketTests: XCTestCase {
    private func refused(_ path: String, _ reason: LocalSocket.Failure = .unsafe) {
        XCTAssertThrowsError(try LocalSocket.checked(path)) { error in
            XCTAssertEqual(error as? LocalSocket.Failure, reason)
        }
    }

    func testPathSelection() {
        let env = ["XDG_RUNTIME_DIR": "/custom/runtime", "XDG_STATE_HOME": "/custom/state"]
        XCTAssertEqual(LocalSocket.external(environment: env, home: "/home/me"), "/custom/runtime/botd/server.sock")
        XCTAssertEqual(LocalSocket.external(environment: ["XDG_RUNTIME_DIR": "relative", "XDG_STATE_HOME": "/state"],
                                             home: "/home/me"), "/state/botd/run/server.sock")
        XCTAssertEqual(LocalSocket.external(environment: ["XDG_STATE_HOME": "relative"], home: "/home/me"),
                       "/home/me/.local/state/botd/run/server.sock")
        for path in ["relative/server.sock", "/tmp/../server.sock", "/tmp/a\0b", "/" + String(repeating: "x", count: 103)] {
            refused(path)
        }
    }

    func testAncestorOwnership() {
        let other: uid_t = getuid() == 1 ? 2 : 1
        XCTAssertFalse(LocalSocket.trustedAncestor(owner: other, mode: 0o755))
        XCTAssertFalse(LocalSocket.trustedAncestor(owner: other, mode: 0o1777))
        XCTAssertFalse(LocalSocket.trustedAncestor(owner: getuid(), mode: 0o775))
        XCTAssertFalse(LocalSocket.trustedAncestor(owner: 0, mode: 0o777))
        XCTAssertTrue(LocalSocket.trustedAncestor(owner: 0, mode: 0o1777))
        XCTAssertTrue(LocalSocket.trustedAncestor(owner: getuid(), mode: 0o755))
    }

    func testPrivateSocketsAndUntrustedPaths() throws {
        let files = FileManager.default
        #if canImport(Darwin)
        let base = "/tmp"
        #else
        let base = files.currentDirectoryPath
        #endif
        var template = Array((base + "/socket-check-XXXXXX").utf8CString)
        let root = String(cString: try XCTUnwrap(mkdtemp(&template)))
        defer { try? files.removeItem(atPath: root) }

        for suffix in ["/botd", "/botd/run", "/.local/state/botd/run", "/run/botd", "/RUNTIME_DIR/botd"] {
            let dir = root + suffix
            try files.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                      attributes: [.posixPermissions: 0o700])
            let path = dir + "/server.sock"
            refused(path, .unavailable)
            try Data().write(to: URL(fileURLWithPath: path))
            refused(path)
            try files.removeItem(atPath: path)

            // Bind only. No listener, traffic, or daemon is needed.
            #if canImport(Darwin)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            #else
            let fd = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
            #endif
            guard fd >= 0 else { return XCTFail("socket failed") }
            defer { _ = close(fd) }
            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            #if canImport(Darwin)
            addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            #endif
            let bytes = path.utf8CString
            guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return XCTFail("fixture path too long") }
            withUnsafeMutableBytes(of: &addr.sun_path) { buffer in
                for (i, byte) in bytes.enumerated() { buffer[i] = UInt8(bitPattern: byte) }
            }
            let result = withUnsafePointer(to: &addr) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    #if canImport(Darwin)
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                    #else
                    Glibc.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                    #endif
                }
            }
            guard result == 0 else { return XCTFail("bind failed") }
            XCTAssertEqual(chmod(path, 0o600), 0)
            XCTAssertEqual(try LocalSocket.checked(path), path)
            XCTAssertEqual(chmod(path, 0o666), 0)
            refused(path)
            XCTAssertEqual(chmod(path, 0o600), 0)
            XCTAssertEqual(chmod(dir, 0o755), 0)
            refused(path)
            XCTAssertEqual(chmod(dir, 0o700), 0)
            XCTAssertEqual(chmod(root, 0o777), 0)
            refused(path)
            XCTAssertEqual(chmod(root, 0o700), 0)

            try files.createSymbolicLink(atPath: root + "/alias", withDestinationPath: dir)
            refused(root + "/alias/server.sock")
            try files.removeItem(atPath: root + "/alias")
            try files.createSymbolicLink(atPath: dir + "/linked.sock", withDestinationPath: path)
            refused(dir + "/linked.sock")
            XCTAssertEqual(try LocalSocket.checked(path), path)
        }
    }
}
