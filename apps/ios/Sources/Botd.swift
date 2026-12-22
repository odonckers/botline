import SwiftUI
import BotlineUI
import Network
import BotdClient

@main
struct BotdApp: App {
    @State private var directory = Directory()
    var body: some Scene {
        WindowGroup { Contacts().environment(directory) }
    }
}

struct Contacts: View {
    @Environment(Directory.self) private var directory
    @State private var search = ""
    @FocusState private var searching: Bool
    @State private var firstHost: String?
    @State private var pendingHost: String?
    @State private var settings = false
    @State private var pairing = false
    @State private var selected: Host?
    @State private var rename: Host?
    @State private var label = ""
    @State private var forget: Host?
    @State private var details: Host?

    var body: some View {
        NavigationStack {
            List {
                if let issue = directory.problem {
                    ProblemView(issue: issue, action: "Reload hosts", perform: directory.reload)
                }
                if !directory.hosts.isEmpty {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search", text: $search)
                            .focused($searching)
                            .accessibilityLabel("Search contacts")
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .onSubmit { searching = false }
                        if !search.isEmpty {
                            Button("Clear search", systemImage: "xmark.circle.fill") {
                                search = ""
                                searching = false
                            }.labelStyle(.iconOnly).buttonStyle(.borderless)
                                .frame(minWidth: BotlineTheme.target, minHeight: BotlineTheme.target)
                        }
                    }
                    .padding(.leading, BotlineTheme.gap).frame(minHeight: BotlineTheme.target)
                    .background(BotlineTheme.surface, in: RoundedRectangle(cornerRadius: BotlineTheme.radius))
                    .listRowSeparator(.hidden)
                }
                ForEach(directory.hosts) { host in
                    hostSection(host, matching: matches(host))
                }
                if !search.trimmed.isEmpty && directory.hosts.allSatisfy({ matches($0).isEmpty }) {
                    ContentUnavailableView.search(text: search)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .overlay {
                if directory.hosts.isEmpty && directory.problem == nil {
                    ContentUnavailableView {
                        Label {
                            Text("Welcome to Botline")
                        } icon: {
                            Image("BotlineMark").resizable().scaledToFit()
                                .frame(width: 48, height: 48).padding(12)
                                .foregroundStyle(BotlineTheme.ink).accessibilityHidden(true)
                        }
                    } description: {
                        Text("Chat with Chief or another bot on your Mac, NAS or server. Start with a trusted address or pairing link.")
                    } actions: {
                        Button { selected = nil; pairing = true } label: {
                            Label("Connect to server", systemImage: "server.rack")
                        }
                        .buttonStyle(BotlineButtonStyle(.primary))
                    }
                }
            }
            .navigationTitle(directory.hosts.isEmpty ? "Botline" : "Contacts")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Connection settings", systemImage: "gearshape") { settings = true }
                        .accessibilityLabel("Botline connection settings")
                }
                if !directory.hosts.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Pair host", systemImage: "plus") { selected = nil; pairing = true }
                    }
                }
            }
            .sheet(item: $details) { host in
                NavigationStack {
                    Form {
                        LabeledContent("Server", value: host.location)
                        LabeledContent("Address", value: "\(host.credentials.host):\(String(host.credentials.port))")
                        LabeledContent("Access", value: host.credentials.role.rawValue)
                        Section("Paired certificate fingerprint") {
                            Text(host.credentials.fingerprint).font(.callout.monospaced())
                        }
                    }
                    .textSelection(.enabled)
                    .navigationTitle("Server details")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { details = nil } }
                }
            }
            .sheet(isPresented: $settings) { ConnectionSettings() }
            .sheet(isPresented: $pairing, onDismiss: {
                firstHost = pendingHost
                pendingHost = nil
            }) {
                PairHost(old: selected) { id in
                    if selected == nil && directory.hosts.count == 1 { pendingHost = id }
                }
            }
            .navigationDestination(item: $firstHost) { id in
                if let host = directory.hosts.first(where: { $0.id == id }) {
                    Feed(host: host, startChat: true)
                }
            }
            .alert("Rename host", isPresented: present($rename)) {
                TextField("Host label", text: $label)
                Button("Save") { if var host = rename { host.alias = label.trimmed; save(host) } }
                    .disabled(!label.valid)
                Button("Cancel", role: .cancel) {}
            }
            .alert("Forget this host and its contacts?", isPresented: present($forget)) {
                Button("Forget", role: .destructive) { if let forget { save(forget, remove: true) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Revoke this device separately on the server.") }

        }
    }

    private func matches(_ host: Host) -> [SavedBot] {
        if search.trimmed.isEmpty || host.location.localizedCaseInsensitiveContains(search.trimmed) {
            return host.contacts
        }
        return host.contacts.filter { $0.alias.localizedCaseInsensitiveContains(search.trimmed) }
    }

    @ViewBuilder
    private func hostSection(_ host: Host, matching contacts: [SavedBot]) -> some View {
        if !contacts.isEmpty || search.trimmed.isEmpty {
            section(host, contacts: contacts)
        }
    }

    private func section(_ host: Host, contacts: [SavedBot]) -> some View {
        Section {
            ForEach(contacts) { contact in
                NavigationLink {
                    Feed(host: host, contact: contact)
                } label: {
                    BotlineContactRow(title: contact.alias.botDisplayName,
                                      subtitle: host.credentials.role == .operator ? "Paired" : "Read only") {
                        BotBadge(icon: contact.localIcon, live: false)
                    }
                }
                .accessibilityLabel(contact.alias.botDisplayName)
                .accessibilityValue(host.credentials.role == .operator ? "Paired" : "Read only")
                .accessibilityHint("Open chat on \(host.location)")
                .accessibilityIdentifier("contact-\(host.id)-\(contact.id.rawValue)")
            }
            .onDelete { indices in
                var updated = host
                let removed = Set(indices.map { contacts[$0].key })
                updated.contacts.removeAll { removed.contains($0.key) }
                save(updated)
            }
        } header: {
            HStack {
                Text(host.location).font(.subheadline.bold())
                Spacer()
                NavigationLink { Feed(host: host) } label: {
                    Image(systemName: "person.badge.plus").frame(width: BotlineTheme.target, height: BotlineTheme.target)
                }
                .accessibilityLabel("Add contact on " + host.location)
                .accessibilityIdentifier("add-" + host.alias)
                Menu {
                    Button("Server details") { details = host }
                    Button("Rename host") { label = host.alias; rename = host }
                    Button("Pair again") { selected = host; pairing = true }
                    Button("Forget host", role: .destructive) { forget = host }
                } label: { Image(systemName: "ellipsis").frame(width: BotlineTheme.target, height: BotlineTheme.target).contentShape(Rectangle()) }
                .accessibilityLabel("Manage " + host.location)
            }
            .textCase(nil)
        }
    }

    func present<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    func save(_ host: Host, remove: Bool = false) {
        do { try directory.save(host, remove: remove) }
        catch { directory.problem = .describe(error) }
    }
}

extension Host {
    var location: String {
        switch alias.lowercased() {
        case "nas": return "NAS"
        case "macbook": return "MacBook"
        default: return alias
        }
    }
}

extension String {
    var botDisplayName: String {
        if self == "it" { return "IT" }
        guard self == lowercased() else { return self }
        return prefix(1).uppercased() + dropFirst()
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool { !trimmed.isEmpty && !contains("@") }
}

private struct Endpoint: Equatable {
    let name: String
    let port: UInt16
    var display: String { (name.contains(":") ? "[\(name)]" : name) + ":\(port)" }

    init?(_ name: String, _ port: UInt16) {
        guard port > 0, name.utf8.count <= 253, !name.isEmpty else { return nil }
        if name.contains(":") {
            guard IPv6Address(name) != nil else { return nil }
        } else {
            let labels = name.split(separator: ".", omittingEmptySubsequences: false)
            guard labels.allSatisfy({ label in
                (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }) else { return nil }
            if name.allSatisfy({ $0.isNumber || $0 == "." }), IPv4Address(name) == nil { return nil }
        }
        self.name = name.lowercased()
        self.port = port
    }

    init?(_ address: String) {
        guard let split = address.lastIndex(of: ":") else { return nil }
        let digits = address[address.index(after: split)...]
        guard digits.allSatisfy(\.isNumber), let port = UInt16(digits) else { return nil }
        var host = String(address[..<split])
        if host.contains(":") {
            guard host.hasPrefix("["), host.hasSuffix("]") else { return nil }
            host = String(host.dropFirst().dropLast())
        }
        self.init(host, port)
    }
}

struct PairHost: View {
    let old: Host?
    var onPaired: ((String) -> Void)? = nil
    @Environment(Directory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var address = ""
    @State private var link = ""
    @State private var busy = false
    @State private var problem: Issue?
    @FocusState private var focus: Field?
    private enum Field { case address, label, link }

    private var displayName: String {
        label.trimmed.isEmpty ? (target?.name ?? "") : label.trimmed
    }

    private var endpoint: Endpoint? { Endpoint(address.trimmed) }
    private var uri: PairingURI? { try? PairingURI(link) }
    private var target: Endpoint? { uri.flatMap { Endpoint($0.host, $0.port) } }
    private var matches: [Host] {
        guard old == nil, let endpoint else { return [] }
        return directory.hosts.filter { Endpoint($0.credentials.host, $0.credentials.port) == endpoint }
    }
    private var issue: Issue? {
        if !address.trimmed.isEmpty && endpoint == nil {
            return .address
        }
        if !link.isEmpty {
            guard let pin = uri?.fingerprint, let target else { return .missing }
            if let endpoint, endpoint != target { return .mismatch }
            if let old, old.credentials.fingerprint != pin { return .identity }
        }
        if !label.isEmpty && !label.valid { return .label }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(directory.route.rawValue, systemImage: "network")
                    BotlineField("Server address", helper: "Enter a host and port or paste a pairing link.",
                                 error: issue == .address ? Issue.address.message : nil, focused: focus == .address) {
                        TextField("nas.example:7443", text: Binding(get: { address }, set: { value in
                            problem = nil
                            if value.trimmed.hasPrefix("botd-pair://") {
                                link = value.trimmed
                                address = ""
                                focus = old == nil ? .label : .link
                            } else { address = value }
                        }))
                        .accessibilityIdentifier("address")
                        .focused($focus, equals: .address).keyboardType(.URL)
                        .submitLabel(.next).onSubmit { focus = old == nil ? .label : .link }
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { focus = .address })
                    if endpoint != nil && link.isEmpty && matches.isEmpty {
                        Label("Pairing required", systemImage: "lock").font(.callout)
                    }
                    if issue == .address {
                        ProblemView(issue: .address, messageInField: true, action: "Edit server") { focus = .address }
                    }
                } footer: {
                    Text("For a tailnet address, connect Tailscale first.")
                }

                ForEach(link.isEmpty ? matches : []) { host in
                    Section("Saved host · " + host.location) {
                        ForEach(host.contacts) { bot in
                            NavigationLink {
                                Feed(host: host, contact: bot)
                            } label: { Label(bot.alias.botDisplayName, systemImage: "bubble.left") }
                            .accessibilityIdentifier("matched-" + host.id + "-" + bot.id.rawValue)
                        }
                        NavigationLink("Browse bots") { Feed(host: host) }
                        Label("Uses the saved certificate ending in " + host.credentials.fingerprint.suffix(12),
                              systemImage: "lock").font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section {
                    BotlineField("Nickname (optional)", focused: focus == .label) {
                        TextField("Home", text: $label)
                            .accessibilityIdentifier("alias")
                            .onChange(of: label) { problem = nil }
                            .disabled(old != nil).focused($focus, equals: .label)
                            .submitLabel(.next).onSubmit { focus = .link }
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded {
                        if old == nil { focus = .label }
                    })
                    BotlineField("Pairing link", focused: focus == .link) {
                        SecureField("botd-pair://…", text: $link)
                            .textContentType(.oneTimeCode)
                            .accessibilityIdentifier("uri")
                            .focused($focus, equals: .link).onChange(of: link) { problem = nil }
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { focus = .link })
                    if let issue = issue ?? problem {
                        if issue != .address {
                            ProblemView(issue: issue, action: recovery(for: issue)) {
                                if issue == .duplicate || issue == .label { focus = .label }
                                else if issue.recovery == .retry { pair() }
                                else { focus = .link }
                            }
                        }
                    } else if let target, let pin = uri?.fingerprint {
                        Label(target.display, systemImage: "lock.shield")
                        Text("Compare this certificate fingerprint with the one on the server before pairing.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Text(pin).font(.footnote.monospaced())

                    }
                } header: { Text(old == nil ? "New pairing" : "Replace device") } footer: {
                    if let old {
                        Text("Replaces device \(old.credentials.device.rawValue) for all saved contacts on this host. Revoke the old device on the server.")
                    } else {
                        Text("Ask the person who runs the server for a one-time pairing link. The address alone doesn’t grant access.")
                    }
                }
                if busy { ProgressView("Pairing… Check that botd is listening on the server.") }
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(busy)
            .navigationTitle("Pair Botline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(old == nil ? "Pair" : "Replace device", action: pair)
                        .disabled(busy || !displayName.valid || uri == nil || issue != nil)
                }
            }
            .onAppear { if let old { label = old.alias } }
            .interactiveDismissDisabled(busy)
        }
    }

    private func recovery(for issue: Issue) -> String {
        if issue == .duplicate || issue == .label { return "Edit name" }
        return issue.recovery == .retry ? "Retry" : "Edit pairing link"
    }

    private func pair() {
        guard let uri, issue == nil, !busy, displayName.valid else { return }
        focus = nil
        problem = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                let id = try await directory.pair(uri, alias: displayName, replacing: old)
                onPaired?(id)
                dismiss()
            }
            catch { problem = .describe(error) }
        }
    }
}
