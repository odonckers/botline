import BotlineUI
import SwiftUI
import BotdClient
import Network

struct Endpoint: Equatable {
    let host: String
    let port: UInt16
    var display: String { (host.contains(":") ? "[\(host)]" : host) + ":\(port)" }

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = value.lastIndex(of: ":"),
              let port = UInt16(value[value.index(after: colon)...]), port != 0 else { return nil }
        let name = String(value[..<colon]).lowercased()
        if name.hasPrefix("["), name.hasSuffix("]") {
            let ip = String(name.dropFirst().dropLast())
            guard IPv6Address(ip) != nil else { return nil }
            host = ip
        } else {
            guard name.count <= 253, name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({
                $0.range(of: #"\A[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\z"#, options: .regularExpression) != nil
            }) else { return nil }
            if name.allSatisfy({ $0.isNumber || $0 == "." }), IPv4Address(name) == nil { return nil }
            host = name
        }
        self.port = port
    }

    static func pairing(_ link: String, matching endpoint: Endpoint? = nil) throws -> PairingURI {
        let uri = try PairingURI(link)
        let authority = link.trimmingCharacters(in: .whitespacesAndNewlines)
            .dropFirst("botd-pair://".count).prefix(while: { $0 != "?" })
        guard uri.fingerprint != nil, let address = Endpoint(String(authority)),
              address.host == uri.host.lowercased(), address.port == uri.port,
              endpoint == nil || endpoint == address else {
            throw BotdError(.invalidURI, "Use a matching botd pairing link with a certificate fingerprint.")
        }
        return uri
    }
}

struct Setup: View {
    @Bindable var session: Session

    var body: some View {
        GeometryReader { geometry in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if session.setup != .welcome {
                    Button("Back", systemImage: "chevron.left") { session.setup = .welcome }
                        .buttonStyle(BotlineButtonStyle(.quiet))
                }
                switch session.setup {
                case .welcome:
                    Image(nsImage: RelayMark.welcome).renderingMode(.template)
                        .foregroundStyle(BotlineTheme.ink).frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                    Text("Welcome to Botline").font(.largeTitle.bold())
                    Text("Choose where your conversations live. You can switch servers later.")
                        .foregroundStyle(.secondary)
                    choice("Run on this Mac", "Keep your bots and conversations on this computer.", "desktopcomputer", .local)
                    choice("Connect to a server", "Reach your bots on a NAS or another computer.", "server.rack", .remote)
                case .local:
                    Text("Run on this Mac").font(.largeTitle.bold())
                    LocalSetup(session: session)
                case .remote:
                    RemoteSetup(session: session)
                case nil: EmptyView()
                }
                if session.client != nil || session.error != nil {
                    Button("Return to current connection") { session.setup = nil }
                }
            }.frame(maxWidth: 490, alignment: .leading).padding(38).frame(maxWidth: .infinity, minHeight: geometry.size.height)
        }.background(Color(nsColor: .windowBackgroundColor))
        }
    }

    func choice(_ title: String, _ detail: String, _ icon: String, _ page: Session.Page) -> some View {
        Button { session.setup = page } label: {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.title2).foregroundStyle(BotlineTheme.ink).frame(width: 42, height: 42).background(BotlineTheme.ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }.padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.separator))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

struct RemoteSetup: View {
    @Bindable var session: Session
    var input: String { session.remoteInput }
    var link: String { session.pairingInput }
    @State private var saved: Credentials?
    @State private var problem: Problem?
    private enum Field { case address, link }
    @FocusState private var focus: Field?
    @State private var invalidAddress = Problem("Check the address", "Enter a host and port, such as nas.example.com:7443, or paste a pairing link.", "invalid_endpoint")

    var body: some View {
        Text("Connect to a server").font(.largeTitle.bold())
        Text("Work stays on your server. Botline won’t start or install anything on this Mac.")
            .foregroundStyle(.secondary)
        if let saved {
            Button("Connect to \(saved.server) · \(saved.host):\(saved.port)", systemImage: "lock.fill") {
                session.connect(existing: saved)
            }
            Divider()
        }
        let invalid = !input.isEmpty && Endpoint(input) == nil && !input.hasPrefix("botd-pair://")
        BotlineField("Server address or pairing link", helper: "Use a host and port or a one-time pairing link.",
                     error: invalid ? invalidAddress.title + ". " + invalidAddress.explanation : nil,
                     focused: focus == .address) {
            Group {
                if input.contains("://") || input.contains("?") || input.contains("@") {
                    SecureField("Private pairing link", text: $session.remoteInput)
                } else {
                    TextField("nas.example.com:7443 or botd-pair://…", text: $session.remoteInput)
                        .autocorrectionDisabled()
                }
            }
            .controlSize(.large).focused($focus, equals: .address)
            .onChange(of: input) { _, _ in
                session.pairingInput = ""
                invalidAddress.expanded = false
                invalidAddress.copied = nil
            }
        }
        if let address = Endpoint(input) {
            Label(address.display, systemImage: "server.rack").textSelection(.enabled)
            if let saved, saved.host.lowercased() == address.host, saved.port == address.port {
                Button("Connect with saved pairing") { session.connect(existing: saved) }
            } else {
                Text("Address recognized. Pairing required.").font(.headline)
                BotlineField("Pairing link", focused: focus == .link) {
                    SecureField("Paste the matching botd-pair:// link", text: $session.pairingInput).focused($focus, equals: .link)
                }
                trust(link, address)
            }
        } else if input.hasPrefix("botd-pair://") {
            trust(input, nil)
        } else if !input.isEmpty {
            ProblemDetails(problem: invalidAddress)
        }
        if let problem { ProblemView(problem: problem) }
        Divider()
        Text("On the server, run botd pair and copy its one-time link. Verify the fingerprint with the server owner. Pairing replaces the preferred host in Keychain.")
            .foregroundStyle(.secondary).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        Color.clear.frame(height: 1).onAppear {
            #if DEBUG
            if CommandLine.arguments.dropFirst().first == "--fixture", CommandLine.arguments.contains("remote") {
                session.remoteInput = "nas.example.com:7443"
            }
            #endif
            focus = .address
            do { saved = try session.loadHost() }
            catch { problem = Problem("Saved server unavailable", "Check Keychain access and reopen this screen.", "keychain_read", cause: error) }
        }
    }

    @ViewBuilder func trust(_ text: String, _ address: Endpoint?) -> some View {
        if let uri = try? Endpoint.pairing(text, matching: address), let pin = uri.fingerprint {
            Label("Verify \(uri.host) on port \(uri.port)", systemImage: "lock.shield")
            Text(pin).font(.caption.monospaced()).textSelection(.enabled)
            Button("Pair and Connect") { session.connect(pairing: text, expected: address) }
                .buttonStyle(BotlineButtonStyle(.primary))
        } else if !text.isEmpty {
            ProblemView(problem: Problem("Check the pairing link", "Request a fresh link with the matching address and certificate fingerprint.", "invalid_pairing_link"))
        }
    }
}

struct LocalSetup: View {
    let session: Session
    @State private var action: ManagedServer.Action?
    var service: ManagedServer { session.service }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label("Existing server", systemImage: "desktopcomputer").font(.headline)
                Text("Connect without changing how the server starts or stops.")
                DisclosureGroup("Connection details") { Text(Session.socket).font(.caption.monospaced()).textSelection(.enabled) }
                Button("Connect to Existing Server") { session.connect(local: true) }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        }
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Label("Managed by Botline", systemImage: "gearshape.2").font(.headline)
                Text("Start this server at login to keep work running after you quit Botline.")
                if !service.permitted {
                    Text("Login service setup is disabled in this preview. Connect to an existing server instead.")
                        .foregroundStyle(.secondary)
                }
                Text(service.stateLabel).fontWeight(.medium)
                if session.route == .managed {
                    Text(session.status == "Connected" ? "Connected · Protocol \(protocolVersion)" : session.status)
                }
                DisclosureGroup("Storage details") { Text(service.root.path).textSelection(.enabled).font(.caption.monospaced()) }
                if let payload = service.payload {
                    Text("botd \(payload.version) · PostgreSQL \(payload.postgres) · Protocol \(payload.wire)").font(.callout)
                    switch service.check {
                    case .compatible:
                        Label("Compatible package", systemImage: "checkmark.circle")
                    case .incompatible:
                        Text("Package or storage version mismatch. Keep your data and open a compatible Botline build.").foregroundStyle(.orange)
                    default:
                        Text("Server files are incomplete. Use a complete Botline package.").foregroundStyle(.orange)
                    }
                } else {
                    Text("This preview doesn’t include a verified server package.").foregroundStyle(.secondary)
                }
                if let problem = service.problem { ProblemView(problem: problem) }
                HStack {
                    if service.status == .enabled {
                        Button("Reconnect") { session.connect(managed: true) }
                        Button("Restart") { action = .restart }.disabled(service.check != .compatible)
                        Button("Use Bundled Update") { action = .update }.disabled(service.check != .compatible)
                    } else {
                        Button("Enable at Login") { action = .enable }
                            .disabled(service.status != .notRegistered || service.check != .compatible)
                    }
                    if service.status == .enabled || service.status == .requiresApproval {
                        Button("Stop and Disable") { action = .stop }
                    }
                }.disabled(service.busy || !service.permitted)
                Button("Refresh Status") { service.refresh() }
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        }.onAppear { service.refresh() }
        .confirmationDialog(action?.rawValue ?? "Manage server", isPresented: Binding(
            get: { action != nil }, set: { if !$0 { action = nil } }
        ), presenting: action) { selected in
            Button(selected.rawValue) {
                Task {
                    await service.perform(selected)
                    if selected != .stop && service.status == .enabled && service.problem == nil {
                        session.connect(managed: true)
                    }
                }
            }
        } message: { _ in
            Text("This changes your login service. Stopping or restarting can interrupt running work. Back up the managed database and attachments before changing versions.")
        }
        DisclosureGroup("Development · Temporary session") {
            TemporaryButton(session: session)
        }
    }
}

struct TemporaryButton: View {
    let session: Session
    var body: some View {
        Text("Temporary data is deleted when Botline quits. Only run a trusted botd executable.")
        Button("Choose botd and start temporary session…") {
            let panel = NSOpenPanel()
            panel.prompt = "Run botd serve"
            panel.message = "This executable will run with your user permissions."
            if panel.runModal() == .OK, let url = panel.url { session.connect(executable: url) }
        }
    }
}
