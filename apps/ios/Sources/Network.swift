import SwiftUI
import BotdClient

enum ConnectionRoute: String {
    case system = "System Network"
    #if BOTLINE_ROUTE_PROBE && DEBUG && targetEnvironment(simulator)
    case synthetic = "Simulated Tailnet"
    #endif

    func pair(_ uri: PairingURI) async throws -> Credentials {
        guard uri.fingerprint != nil else { throw Issue.missing }
        #if BOTLINE_ROUTE_PROBE && DEBUG && targetEnvironment(simulator)
        if self == .synthetic {
            let proxy = try SimulatedRoute.proxy(host: uri.host, port: uri.port)
            do { return try await Client.pair(uri, deviceName: "iOS", route: proxy) }
            catch { throw SimulatedRoute.failure(error) }
        }
        guard uri.host != SimulatedRoute.host else { throw SimulatedRoute.notSelected }
        #endif
        return try await Client.pair(uri, deviceName: "iOS")
    }

    func connect(_ credentials: Credentials) async throws -> Client {
        #if BOTLINE_ROUTE_PROBE && DEBUG && targetEnvironment(simulator)
        if self == .synthetic {
            let proxy = try SimulatedRoute.proxy(host: credentials.host, port: credentials.port)
            do { return try await Client.connect(credentials, route: proxy) }
            catch { throw SimulatedRoute.failure(error) }
        }
        guard credentials.host != SimulatedRoute.host else { throw SimulatedRoute.notSelected }
        #endif
        return try await Client.connect(credentials)
    }
}

struct ConnectionSettings: View {
    @Environment(Directory.self) private var directory
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Botline connections") {
                    LabeledContent(directory.route.rawValue, value: "Active")
                    Text("Botline connects to an existing botd server on your Mac, NAS or another host. Your bots run there, even when you close the app.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Text("Built-in Tailscale · Unavailable")
                    Text("This build doesn’t include in-app Tailscale sign-in.")
                        .foregroundStyle(.secondary)
                }
                #if BOTLINE_ROUTE_PROBE && DEBUG && targetEnvironment(simulator)
                if SimulatedRoute.enabled { RouteProbeSettings() }
                #endif
                Section("Trust") {
                    Text("Changing networks never changes the saved certificate or grants bot access. Pair each server separately.")
                }
            }
            .navigationTitle("Connection settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

#if BOTLINE_ROUTE_PROBE && DEBUG && targetEnvironment(simulator)
// The disposable test target has no node, login capability or access to production hosts.
// Only the route test runner produces this file. Never store its credential in Keychain.
private enum SimulatedRoute {
    static let host = "botd.invalid"
    static let authorization = Issue("Authorization required", "Authorize the simulated route in the test fixture, then check again.", "Botline.RouteProbe (authorization_required) · The test adapter has no active session.", recovery: .retry)
    static let offline = Issue("Test route offline", "Reconnect the test adapter and try again.", "Botline.RouteProbe (offline) · No verified connection through the local proxy.", recovery: .retry)
    static let notSelected = Issue("Test route required", "Select Simulated Tailnet in Connection settings for this test server.", "Botline.RouteProbe (not_selected) · The fixture cannot use System Network.")
    private static var folder: URL? {
        let env = ProcessInfo.processInfo.environment
        guard env["BOTD_FIXTURE"] == "route-probe", let path = env["BOTD_ROUTE_FOLDER"],
              path.range(of: #"\A/private/tmp/ios-route-[a-zA-Z0-9_-]+\z"#, options: .regularExpression) != nil else { return nil }
        return URL(fileURLWithPath: path)
    }
    static var enabled: Bool { folder != nil }

    struct Fixture: Decodable {
        let target: UInt16
        let proxy: UInt16
        let password: String
    }

    static func read() throws -> Fixture {
        guard let folder else { throw offline }
        let state = try? String(contentsOf: folder.appendingPathComponent("route-state"), encoding: .utf8)
        if state == "authorization" { throw authorization }
        guard state == "ready",
              let data = try? Data(contentsOf: folder.appendingPathComponent("adapter.json")),
              let fixture = try? JSONDecoder().decode(Fixture.self, from: data),
              fixture.proxy > 0, fixture.target > 0, fixture.password.utf8.count == 32 else { throw offline }
        return fixture
    }

    static func proxy(host: String, port: UInt16) throws -> EmbeddedRoute {
        let config = try read()
        guard host == self.host, port == config.target else {
            throw Issue("Server outside test route", "Use the designated test server or explicitly select System Network.", "Botline.RouteProbe (destination_denied) · Destination outside fixture scope.")
        }
        return try EmbeddedRoute(loopbackPort: config.proxy, proxyCredential: config.password)
    }

    static func failure(_ error: Error) -> Issue {
        if let error = error as? BotdError, error.code == .unreachable { return offline }
        return .describe(error)
    }
}

private struct RouteProbeSettings: View {
    @Environment(Directory.self) private var directory
    @State private var problem: Issue?

    var body: some View {
        Section {
            if directory.route == .system {
                Button("Use simulated route", systemImage: "point.3.connected.trianglepath.dotted") {
                    directory.route = .synthetic
                    refresh()
                }
            } else {
                if let problem {
                    ProblemView(issue: problem, action: "Check again", perform: refresh)
                } else {
                    Label("Test adapter ready", systemImage: "checkmark.circle")
                    Text("Pair the server separately to verify its identity.").foregroundStyle(.secondary)
                }
                Button("Use System Network") {
                    directory.route = .system
                    problem = nil
                }
            }
        } header: { Text("Simulator only") } footer: {
            Text("A local test proxy for Botline only. No Tailscale account or VPN is connected. This choice lasts until you close the app.")
        }
        .onAppear { if directory.route == .synthetic { refresh() } }
    }

    private func refresh() {
        do { _ = try SimulatedRoute.read(); problem = nil }
        catch { problem = .describe(error) }
    }
}
#endif
