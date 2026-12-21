import XCTest
import AppKit
import ServiceManagement
import BotdClient
@testable import BotdMac

@MainActor private final class DisposableAgent: Registrar {
    var status = SMAppService.Status.notRegistered
    var requests: [String] = []
    var approval = false
    var child: Process?
    let helper: URL
    let root: URL

    init(_ contents: URL, _ root: URL) {
        self.helper = contents.appendingPathComponent("Helpers/BotlineServer")
        self.root = root
    }

    func register() throws {
        requests.append("register")
        if approval { status = .requiresApproval; return }
        let process = Process()
        process.executableURL = helper
        process.arguments = [root.path]
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": root.path]
        try process.run()
        child = process
        status = .enabled
    }

    func unregister() async throws {
        requests.append("unregister")
        finish()
        status = .notRegistered
    }

    func finish() {
        if let child, child.isRunning {
            child.terminate()
            child.waitUntilExit()
        }
        child = nil
    }
}

final class ServerTests: XCTestCase {
    func testSavedContactRequiresVerifiedHostAndStableLog() throws {
        let pin = String(repeating: "1", count: 64)
        let payload = ["fingerprint": pin, "bot": "00000000-0000-4000-8000-000000000008"]
        let key = try JSONDecoder().decode(ContactKey.self, from: JSONEncoder().encode(payload))
        let log = Wire.LogId(rawValue: UUID().uuidString)
        let host = HostBinding(log: log, certificate: pin, device: nil)
        let record = SavedContact(key: key, address: "hidden@home", log: log)
        let loaded = try JSONDecoder().decode(SavedContact.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(loaded, record)
        XCTAssertEqual(loaded.friendlyName, "Hidden")
        XCTAssertTrue(loaded.belongs(to: host))
        XCTAssertFalse(loaded.belongs(to: nil))
        XCTAssertFalse(loaded.belongs(to: HostBinding(log: log, certificate: nil, device: nil)))
        XCTAssertFalse(loaded.belongs(to: HostBinding(log: log, certificate: String(repeating: "2", count: 64), device: nil)))
        XCTAssertFalse(loaded.belongs(to: HostBinding(log: .init(rawValue: UUID().uuidString), certificate: pin, device: nil)))
        XCTAssertFalse(SavedContact(key: key, address: "hidden@home", log: nil).belongs(to: host))
        XCTAssertTrue(SavedContact(key: key, address: nil, log: nil).belongs(to: host))
    }

    func testFieldCatalogue() throws {
        let fields = BotField.common + BotField.access
        XCTAssertEqual(Set(fields.map(\.id)).count, 15)
        for field in fields {
            XCTAssertNil(field.encoded(String(repeating: "x", count: 8001)))
            if !field.options.isEmpty { XCTAssertNil(field.encoded("unsupported")) }
            for option in field.options { XCTAssertEqual(field.encoded(option), option) }
        }
        XCTAssertNil(fields.first { $0.id == "soul" }?.encoded("../private"))
        XCTAssertNil(fields.first { $0.id == "access.ask_before" }?.encoded("unknown"))
        XCTAssertNil(fields.first { $0.id == "instructions" }?.encoded("  "))
        XCTAssertEqual(fields.first { $0.id == "access.talk_to" }?.encoded("team, chief"), #"["team","chief"]"#)
    }

    @MainActor func testRedactedDetails() async throws {
        let secret = "bdt_PRIVATE botd-pair://example.org:7443?code=SECRET personal data"
        let cause = NSError(domain: NSPOSIXErrorDomain, code: 2, userInfo: [NSLocalizedDescriptionKey: secret])
        let wrapper = NSError(domain: NSCocoaErrorDomain, code: 260, userInfo: [NSUnderlyingErrorKey: cause])
        let problem = Problem.connection(wrapper, route: .external)
        XCTAssertFalse(problem.expanded)
        XCTAssertTrue(problem.details.contains("NSPOSIXErrorDomain · 2"))
        XCTAssertTrue(problem.details.contains("NSCocoaErrorDomain · 260"))
        XCTAssertFalse(problem.details.contains("PRIVATE"))
        let sdk = Problem.connection(BotdError(.certificateChanged, secret), route: .remote)
        XCTAssertTrue(sdk.requiresPairing)
        XCTAssertTrue(sdk.details.contains("certificate_changed"))
        XCTAssertFalse(sdk.details.contains("SECRET"))
    }

    @MainActor func testStillPreview() async throws {
        let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("chief.png")
        XCTAssertNil(StillIcon.load(URL(string: "https://example.invalid/avatar")!, in: root))
        for invalid in [Data("<svg/>".utf8), Data(repeating: 0, count: 262145)] {
            try invalid.write(to: file)
            XCTAssertNil(StillIcon.load(file, in: root))
        }
        for width in [513, 32] {
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 32,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: file)
            XCTAssertEqual(StillIcon.load(file, in: root) != nil, width == 32)
        }
        let link = root.appendingPathComponent("alias.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertNil(StillIcon.load(link, in: root))
        XCTAssertNil(StillIcon.load(file, in: root.deletingLastPathComponent()))
    }

    func testAuthorizedEntriesAndFieldCoverage() throws {
        typealias Object = [String: Any]
        func fixture(_ name: String) throws -> Object {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/" + name + ".json")
            return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Object)
        }
        func entries(_ query: Object) throws -> [[String: String]] {
            let response = try XCTUnwrap(query["response"] as? Object)
            XCTAssertEqual(response["kind"] as? String, "contacts")
            return try XCTUnwrap(response["entries"] as? [[String: String]])
        }
        let editor = try fixture("bot-editor-v1")
        let fields = try XCTUnwrap(editor["fields"] as? [String])
        XCTAssertEqual(fields.count, 20)
        XCTAssertEqual(Set(fields), Set((BotField.common + BotField.access).map(\.id))
            .union(["contact","avatar","avatar_still","model_options","id"]))
        let visible = try XCTUnwrap(editor["visible"] as? Object)
        let entry = try XCTUnwrap(entries(visible).first)
        XCTAssertEqual(AvatarStyle.motion(entry["avatar"], online: true, reduced: false), .orbit)
        let queries = try XCTUnwrap(fixture("contact-directory-v1")["queries"] as? [Object])
        let listed = try entries(queries[0])
        XCTAssertEqual(listed.compactMap { $0["name"] }, ["chief"])
        XCTAssertNil(AvatarStyle.motion(listed.first?["avatar"], online: true, reduced: false))
        XCTAssertEqual(try entries(queries[2]).first?["name"], "hidden")
        XCTAssertTrue(try entries(queries[3]).isEmpty)
        let id = Wire.BotId(rawValue: try XCTUnwrap(entry["id"]))
        let other = Wire.BotId(rawValue: UUID().uuidString)
        XCTAssertEqual(Session.preferredChief(known: nil, authorized: [(id, "chief")]), id)
        XCTAssertEqual(Session.preferredChief(known: id, authorized: [(other, "chief"), (id, "captain")]), id)
        XCTAssertNil(Session.preferredChief(known: id, authorized: [(other, "chief")]))
        XCTAssertNil(Session.preferredChief(known: nil, authorized: []))
        XCTAssertNil(AvatarStyle.motion("future", online: true, reduced: false))
        for style in AvatarStyle.allCases {
            XCTAssertEqual(AvatarStyle.motion(style.rawValue, online: true, reduced: false), style)
            XCTAssertNil(AvatarStyle.motion(style.rawValue, online: true, reduced: true))
            XCTAssertNil(AvatarStyle.motion(style.rawValue, online: false, reduced: false))
        }
    }

    func testEndpoints() throws {
        XCTAssertEqual(Endpoint("NAS.example.org:7443")?.host, "nas.example.org")
        XCTAssertEqual(Endpoint("[::1]:7443")?.port, 7443)
        for bad in ["https://example.org:443","tcp://example.org:7443","host:0","host:65536","host:7443/path","a@b:80","host","127.0.0.999:99"] {
            XCTAssertNil(Endpoint(bad))
        }
        let uri = "botd-pair://nas.example.org:7443?code=7KQ2-M9XD-4TRB-HC0W"
        XCTAssertThrowsError(try Endpoint.pairing(uri))
        let valid = uri + "&fp=" + String(repeating: "1", count: 64)
        XCTAssertThrowsError(try Endpoint.pairing(valid, matching: Endpoint("other:7443")))
        XCTAssertNoThrow(try Endpoint.pairing(valid, matching: Endpoint("nas.example.org:7443")))
    }

    @MainActor func testLifecycle() async throws {
        let files = FileManager.default
        let tmp = URL(fileURLWithPath: "/tmp/mac-test-" + UUID().uuidString.prefix(10))
        let root = tmp.appendingPathComponent("server")
        let contents = tmp.appendingPathComponent("Contents")
        let manifest = contents.appendingPathComponent("Resources/Server.json")
        let registrar = DisposableAgent(contents, root)
        let service = ManagedServer(registrar: registrar, contents: contents, root: root, permitted: true)
        try files.createDirectory(at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { registrar.finish(); try? files.removeItem(at: tmp) }
        let prefs = FixtureDefaults()
        let session = Session(defaults: prefs, service: service)
        session.loadHost = { nil }
        session.start()
        XCTAssertEqual(session.setup, .welcome)
        session.connect()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(session.route, .remote)
        XCTAssertNil(session.client)
        XCTAssertNotNil(session.error)
        XCTAssertTrue(registrar.requests.isEmpty)
        XCTAssertFalse(files.fileExists(atPath: root.path))
        await service.perform(.enable)
        XCTAssertEqual(service.check, .missing)
        try files.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        func manifestVersion(_ version: String) throws {
            try JSONEncoder().encode(Payload(version: version, wire: 1, postgresMajor: 17)).write(to: manifest)
        }
        try manifestVersion("0.1.0")
        await service.perform(.enable)
        XCTAssertEqual(service.check, .incompatible)
        try manifestVersion(RuntimeLayout.version)
        await service.perform(.enable)
        XCTAssertEqual(service.check, .incomplete)
        XCTAssertTrue(registrar.requests.isEmpty)

        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let helpers = contents.appendingPathComponent("Helpers")
        try files.createDirectory(at: helpers, withIntermediateDirectories: true)
        let agents = contents.appendingPathComponent("Library/LaunchAgents")
        try files.createDirectory(at: agents, withIntermediateDirectories: true)
        try files.copyItem(at: project.appendingPathComponent("Service/" + Agent.plist), to: agents.appendingPathComponent(Agent.plist))
        let botd = project.appendingPathComponent(".runtime/target/debug/botd")
        let pg = project.appendingPathComponent(".runtime/postgresql-17.12/stage/Botline/PostgreSQL")
        guard files.isExecutableFile(atPath: botd.path), files.fileExists(atPath: pg.path) else {
            throw XCTSkip("Requires the scratch managed-runtime build.")
        }
        try files.createSymbolicLink(at: helpers.appendingPathComponent("botd"), withDestinationURL: botd)
        try files.createSymbolicLink(at: helpers.appendingPathComponent("PostgreSQL"), withDestinationURL: pg)
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compiler.arguments = ["swiftc", "-D", "SERVER_FIXTURE", project.appendingPathComponent("Service/main.swift").path, project.appendingPathComponent("Sources/BotdMac/RuntimeLayout.swift").path, "-o", registrar.helper.path]
        try compiler.run()
        compiler.waitUntilExit()
        XCTAssertEqual(compiler.terminationStatus, 0)
        registrar.approval = true
        await service.perform(.enable)
        XCTAssertEqual(service.check, .compatible)
        XCTAssertEqual(service.status, .requiresApproval)
        XCTAssertNil(registrar.child)
        await service.perform(.stop)
        registrar.approval = false
        await service.perform(.enable)
        for action in [ManagedServer.Action.enable, .restart, .update] {
            if action != .enable { await service.perform(action) }
            XCTAssertNil(service.problem)
            let viewer = Session(defaults: prefs, service: service)
            viewer.connect(managed: true)
            for _ in 0..<250 {
                if viewer.error != nil || viewer.shellSync == .live && viewer.shell != nil || registrar.child?.isRunning != true { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(viewer.status, "Connected", viewer.error?.details ?? "No managed hello")
            XCTAssertNil(viewer.owned)
            XCTAssertNotNil(viewer.shell)
            XCTAssertEqual(viewer.shellSync, .live)
            XCTAssertNil(viewer.contacts.first?.key)
            if action == .enable {
                let app = Process()
                let output = Pipe()
                app.executableURL = project.appendingPathComponent("Botline.app/Contents/MacOS/BotdMac")
                app.environment = ["HOME": root.path, "XDG_RUNTIME_DIR": root.appendingPathComponent("run").path,
                                   "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
                app.arguments = ["--fixture","managed-viewer"]
                app.standardOutput = output
                app.currentDirectoryURL = tmp
                try app.run()
                app.waitUntilExit()
                let report = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                XCTAssertEqual(app.terminationStatus, 0)
                XCTAssertTrue(report.contains("managed-viewer Connected Managed by Botline"), report)
                XCTAssertTrue(registrar.child?.isRunning == true)
                print("Viewer quit with service alive", registrar.child?.isRunning == true)
            }
            await viewer.client?.close()
            XCTAssertTrue(registrar.child?.isRunning == true)
            print("Fixture", action.rawValue, "server alive after disconnect", registrar.child?.isRunning == true)
        }
        let last = try XCTUnwrap(registrar.child)
        await service.perform(.stop)
        XCTAssertFalse(last.isRunning)
        XCTAssertTrue(files.fileExists(atPath: root.appendingPathComponent("data/botd/postgres").path))
        XCTAssertEqual(registrar.requests, ["register","unregister","register","unregister","register","unregister","register","unregister"])
    }
}
