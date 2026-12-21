import Foundation
import ServiceManagement
import BotdClient

struct Payload: Codable, Equatable {
    let version: String
    let wire: Int64
    let postgresMajor: Int
    var revision = RuntimeLayout.revision
    var postgres = RuntimeLayout.postgres
    var memory = false

    enum Check: Equatable {
        case missing, incomplete, incompatible, compatible
    }

    static func inspect(_ contents: URL) -> (Payload?, Check) {
        let files = FileManager.default
        let manifest = contents.appendingPathComponent("Resources/Server.json")
        guard files.fileExists(atPath: manifest.path) else { return (nil, .missing) }
        guard let data = try? Data(contentsOf: manifest),
              let payload = try? JSONDecoder().decode(Self.self, from: data) else { return (nil, .incomplete) }
        guard payload.wire == protocolVersion, payload.version == RuntimeLayout.version, payload.postgresMajor == 17,
              payload.revision == RuntimeLayout.revision, payload.postgres == RuntimeLayout.postgres, !payload.memory
        else { return (payload, .incompatible) }
        let helpers = contents.appendingPathComponent("Helpers")
        let paths = ["BotlineServer", "botd"] + ["postgres", "pg_ctl", "initdb", "pg_dump", "pg_restore"].map { "PostgreSQL/bin/" + $0 }
        guard paths.allSatisfy({ files.isExecutableFile(atPath: helpers.appendingPathComponent($0).path) }),
              ["lib/libpq.5.dylib","lib/postgresql/plpgsql.dylib","share/postgresql/postgres.bki"].allSatisfy({
                  files.fileExists(atPath: helpers.appendingPathComponent("PostgreSQL/" + $0).path)
              }), files.fileExists(atPath: contents.appendingPathComponent("Library/LaunchAgents/" + Agent.plist).path)
        else { return (payload, .incomplete) }
        return (payload, .compatible)
    }
}

@MainActor protocol Registrar {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() async throws
}

struct Agent: Registrar {
    nonisolated static let plist = "sh.botd.mac.preview.server.plist"
    private var service: SMAppService { .agent(plistName: Self.plist) }
    var status: SMAppService.Status { service.status }
    func register() throws { try service.register() }
    func unregister() async throws { try await service.unregister() }
}

@MainActor @Observable
final class ManagedServer {
    enum Action: String, Identifiable {
        case enable = "Enable at Login", stop = "Stop and Disable", restart = "Restart", update = "Use Bundled Update"
        var id: String { rawValue }
    }

    let root: URL
    let contents: URL
    var socket: String { root.appendingPathComponent("run/botd/server.sock").path }
    private let registrar: any Registrar
    let permitted: Bool
    var status: SMAppService.Status = .notRegistered
    enum Health: String {
        case idle = "Not connected", waiting = "Waiting for server…", ready = "Storage ready",
             failed = "Server unavailable", offline = "Disconnected"
    }
    var health: Health = .idle
    var busy = false
    var problem: Problem?
    var payload: Payload?
    var check: Payload.Check = .missing

    init(registrar: any Registrar, contents: URL, root: URL, permitted: Bool) {
        self.registrar = registrar
        self.contents = contents
        self.root = root
        self.permitted = permitted
    }

    static func preview() -> ManagedServer {
        ManagedServer(registrar: Agent(), contents: Bundle.main.bundleURL.appendingPathComponent("Contents"),
                      root: RuntimeLayout.root,
                      permitted: false)
    }

    func refresh() {
        (payload, check) = Payload.inspect(contents)
        if permitted { status = registrar.status }
        if status != .enabled { health = .idle }
        if check == .compatible && !RuntimeLayout.usable(root) { check = .incompatible }
    }

    var stateLabel: String {
        switch status {
        case .enabled: return "Enabled at login · " + health.rawValue
        case .requiresApproval: return "Approval required in System Settings → General → Login Items"
        case .notFound: return "Service definition missing"
        default: return "Not enabled"
        }
    }

    func perform(_ action: Action) async {
        guard !busy else { return }
        busy = true
        defer { busy = false; refresh() }
        problem = nil
        refresh()
        guard permitted else { problem = Problem("Service unavailable", "This preview cannot enable a login service.", "preview"); return }
        guard action == .stop || (check == .compatible && socket.utf8.count < 104) else {
            problem = Problem("Server package unavailable", "Check the bundled version, PostgreSQL tools and socket path length.", "payload")
            return
        }
        do {
            if action != .enable {
                guard status == .enabled || (action == .stop && status == .requiresApproval) else {
                    problem = Problem("Service disabled", "Enable the service before restarting it.", "disabled")
                    return
                }
                try await registrar.unregister()
                if action == .stop { return }
            } else if status != .notRegistered {
                problem = Problem("Check service status", stateLabel, "registration")
                return
            }
            try registrar.register()
            health = .waiting
        } catch { problem = Problem("Service change failed", "Refresh the status and check your login item approval.", "registration", cause: error) }
    }
}
