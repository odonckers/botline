import BotdClient
import SwiftUI
import BotlineUI

struct Feed: View {
    let host: Host
    var contact: SavedBot?
    var startChat = false
    @State private var selected: Wire.BotId?
    @State private var checking: ContactKey?
    @State private var profile = false
    @State private var showingTasks = false
    @State private var answeredRequests = Set<Wire.RequestId>()
    @State private var editing: DirectoryContact?
    @State private var quickEdit: DirectoryContact?
    @State private var serverAvatar: BotdClient.BotSettings.Avatar?
    @FocusState private var addressFocused: Bool
    @State private var address = ""
    @State private var exact: DirectoryContact?
    @State private var lookupIssue: Issue?
    @State private var looking = false
    @Environment(Directory.self) private var directory
    @Environment(\.dismiss) private var dismiss
    @State private var failure: Issue?
    @State private var threadFailure: Issue?
    @State private var repairing = false
    @State private var draft = ""
    @State private var role: Wire.Role?
    @State private var bots: [DirectoryContact] = []
    @State private var status = "Connecting…"
    @State private var client: Client?
    @State private var attempt = 0
    @State private var transcript: ThreadState?
    @State private var threadStatus = ""

    private var active: DirectoryContact? {
        guard let contact, contact.key.fingerprint == host.credentials.fingerprint else { return nil }
        return bots.first { $0.key == contact.key && $0.address == contact.address }
    }

    private var standing: Wire.ThreadId? { active?.standingThread }

    private var canViewTasks: Bool {
        role == .operator && host.credentials.role == .operator && client != nil
            && standing != nil && transcript?.stream.thread?.id == standing && threadStatus.isEmpty
            && status.isEmpty && failure == nil && threadFailure == nil
            && current != nil && directory.hosts.first(where: { $0.id == host.id })?.credentials == host.credentials
    }

    private var current: SavedBot? {
        directory.hosts.first { $0.id == host.id }?.contacts.first { $0.key == contact?.key }
    }

    private var displayIcon: String? {
        switch current?.localIcon {
        case "buddy": return "blink"
        case nil, "server":
            if let serverAvatar {
                return serverAvatar.value.flatMap { DirectoryContact.Avatar(rawValue: $0)?.rawValue }
            }
            return active?.avatar?.rawValue
        default: return current?.localIcon
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let issue = failure ?? threadFailure {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Label(host.location, systemImage: "server.rack").foregroundStyle(.secondary)
                        ProblemView(issue: issue, action: issue.recovery == .pairAgain ? "Pair again" : "Retry") {
                            if issue.recovery == .pairAgain { repairing = true }
                            else { attempt += 1 }
                        }
                    }.frame(maxWidth: 560, alignment: .leading).padding()
                }.frame(maxHeight: transcript == nil ? .infinity : 270)
            } else if !status.isEmpty {
                ProgressView(status).padding()
            }
            if let contact {
                if standing == nil && status.isEmpty && failure == nil {
                    ContentUnavailableView("No standing thread", systemImage: "bubble.left",
                        description: Text("Check the saved bot’s identity on the host."))
                }
                if !threadStatus.isEmpty { Text(threadStatus).padding() }
                if let transcript {
                    Conversation(transcript: transcript, name: contact.alias.botDisplayName, icon: displayIcon, live: failure == nil && threadStatus.isEmpty)
                } else if failure == nil && threadFailure == nil { Spacer() }
            } else { candidates }
        }
        .safeAreaInset(edge: .bottom) {
            if let contact, let role {
                if role == .operator, let client, let standing, let active, transcript?.stream.thread?.id == standing {
                    Composer(client: client, thread: standing, host: host, selection: active,
                             live: status.isEmpty && threadStatus.isEmpty && failure == nil && threadFailure == nil,
                             name: contact.alias.botDisplayName,
                             openProfile: { profile = true }, openSettings: { quickEdit = active },
                             draft: $draft)
                        .id(standing)
                } else if role != .operator {
                    Label("Read only · " + role.rawValue, systemImage: "lock")
                        .font(.callout).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule()).padding(8)
                }
            }
        }
        .navigationTitle(contact?.alias.botDisplayName ?? (startChat ? "Start a chat" : "Add from \(host.location)"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selected) { id in
            if let savedHost = directory.hosts.first(where: { $0.id == host.id }),
               let bot = savedHost.contacts.first(where: { $0.id == id }) {
                Feed(host: savedHost, contact: bot)
            }
        }
        .toolbar {
            if let contact {
                if canViewTasks {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showingTasks = true } label: {
                            Label("Tasks", systemImage: "checklist")
                        }.accessibilityIdentifier("contact-tasks")
                    }
                }
                ToolbarItem(placement: .principal) {
                    Button { profile = true } label: {
                        HStack(spacing: 7) {
                            BotBadge(icon: displayIcon, live: active != nil && failure == nil && threadFailure == nil && threadStatus.isEmpty)
                            Text(contact.alias.botDisplayName).font(.headline).lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Profile for " + contact.alias.botDisplayName)
                    .accessibilityHint("Show details on " + host.location)
                }

            }
        }
        .onChange(of: canViewTasks) { _, allowed in
            if !allowed { showingTasks = false }
        }
        .sheet(isPresented: $showingTasks) {
            if canViewTasks, let contact, let client, let standing {
                TaskBrowser(client: client, host: host, bot: contact.id, standing: standing,
                            name: contact.alias.botDisplayName, icon: displayIcon, answered: $answeredRequests)
                    .id(standing)
            }
        }
        .sheet(isPresented: showing($quickEdit)) {
            if let quickEdit, let current { settings(for: current, selection: quickEdit) }
        }
        .sheet(isPresented: $profile) {
            if let current {
                NavigationStack {
                    Form {
                        VStack(spacing: 8) {
                            BotBadge(icon: displayIcon, live: active != nil && failure == nil && threadFailure == nil && threadStatus.isEmpty)
                                .scaleEffect(2).padding(18)
                            Text(current.alias.botDisplayName).font(.title2.bold())
                        }.frame(maxWidth: .infinity).listRowBackground(Color.clear)
                        Section {
                            LabeledContent("Server", value: host.location)
                            LabeledContent("Access", value: host.credentials.role == .operator ? "Operator" : "Read only")
                            LabeledContent("Contact icon", value: displayIcon?.capitalized ?? "Botline")
                            if let address = current.address {
                                LabeledContent("Address", value: address).textSelection(.enabled)
                            }
                        }
                        if role != .operator && active != nil {
                            Text("Only an authorized operator can change server settings.")
                            Button("Contact settings") { editing = active }
                        }
                    }
                    .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { profile = false } }
                        if role == .operator && active != nil && status.isEmpty && failure == nil {
                            ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = active } }
                        }
                    }
                    .sheet(isPresented: showing($editing)) {
                        if let editing { settings(for: current, selection: editing) }
                    }
                }
            }
        }
        .sheet(isPresented: $repairing, onDismiss: {
            if directory.hosts.first(where: { $0.id == host.id })?.credentials != host.credentials { dismiss() }
        }) { PairHost(old: host) }
        .task(id: attempt) { await follow() }
        .task(id: active) {
            transcript = nil
            threadFailure = nil
            threadStatus = ""
            guard let standing, let client, let contact, let active else { return }
            let view: LiveView<ThreadState>
            do { view = try await client.subscribeContact(active) }
            catch {
                if !Task.isCancelled { threadFailure = .describe(error) }
                return
            }
            defer { view.close() }
            for await state in view.updates {
                let hello = await client.hello
                guard !Task.isCancelled, self.client === client else { return }
                guard host.accepts(hello) else {
                    transcript = nil
                    threadFailure = .identity
                    return
                }
                threadFailure = state.sync == .failed ? .unavailable : nil
                threadStatus = switch state.sync {
                case .live: ""
                case .syncing: "Loading thread…"
                case .failed: ""
                case .stale: "Stale transcript"
                }
                if let thread = state.value?.stream.thread {
                    guard thread.id == standing, case .standing(let owner) = thread.role,
                          owner.bot == contact.id else {
                        transcript = nil
                        threadFailure = .identity
                        return
                    }
                    transcript = state.value
                } else {
                    transcript = nil
                    if state.sync == .live { threadStatus = "Waiting for thread creation" }
                }
            }
        }
    }

    private func showing(_ selection: Binding<DirectoryContact?>) -> Binding<Bool> {
        Binding(get: { selection.wrappedValue != nil }, set: { if !$0 { selection.wrappedValue = nil } })
    }

    private func settings(for bot: SavedBot, selection: DirectoryContact) -> some View {
        BotSettings(host: host, bot: bot, selection: selection, canPreview: role == .operator,
                    client: role == .operator && failure == nil && status.isEmpty && active?.key == selection.key ? client : nil,
                    serverAvatar: $serverAvatar)
    }

    private var candidates: some View {
        List {
            if status.isEmpty && failure == nil {
                Section(startChat ? host.location : "Public bots") {
                    if bots.isEmpty {
                        ContentUnavailableView("No public bots", systemImage: "person.2",
                            description: Text("Ask the server owner to share a bot or enter a private bot’s exact address below."))
                    } else if choices.isEmpty {
                        Text("All listed bots are saved.")
                    }
                    ForEach(choices, id: \.bot) { bot in
                        candidate(bot, exactResult: false)
                    }
                }
                Section {
                    BotlineField("Bot address", helper: "Use the exact name on " + host.credentials.server + " for a private bot.", focused: addressFocused) {
                        TextField("name@" + host.credentials.server, text: $address)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($addressFocused).keyboardType(.emailAddress).accessibilityLabel("Bot address")
                            .accessibilityIdentifier("bot-address")
                            .onChange(of: address) { exact = nil; lookupIssue = nil }
                    }
                    Button("Look up address") { lookup() }.botlineButton(.quiet, loading: looking && checking == nil)
                        .disabled(address.trimmed.isEmpty || looking)
                    if let lookupIssue { ProblemView(issue: lookupIssue) }
                    if let exact { candidate(exact, exactResult: true) }
                } header: { Text("Add by address") }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { attempt += 1 }
    }

    private func lookup() {
        guard let client else { return }
        addressFocused = false
        let input = address.trimmed
        looking = true
        exact = nil
        lookupIssue = nil
        Task {
            defer { looking = false }
            do {
                let result = try await client.contactDirectory(address: input)
                guard self.client === client, address.trimmed == input, failure == nil else { return }
                guard case .available(let rows) = result else { throw Issue.unsupported }
                guard let row = rows.first else { throw Issue.privateAddress }
                exact = row
            } catch {
                if self.client === client && address.trimmed == input { lookupIssue = .describe(error) }
            }
        }
    }

    private func candidate(_ bot: DirectoryContact, exactResult: Bool) -> some View {
        let pending = checking != nil && checking == bot.key
        let prompt = bot.standingThread == nil ? "Chat unavailable" : "Save and open chat"
        return Button {
            guard let client else { return }
            looking = true
            checking = bot.key
            Task {
                defer { looking = false; checking = nil }
                do {
                    guard case .available(let rows) = try await client.contactDirectory(address: bot.address),
                          rows.first == bot, self.client === client, failure == nil else { throw Issue.changedBot }
                    try directory.add(bot, to: host)
                    if startChat { selected = bot.bot } else { dismiss() }
                } catch { if self.client === client { failure = .describe(error) } }
            }
        } label: {
            BotlineContactRow(title: bot.botName.botDisplayName,
                              subtitle: pending ? "Verifying contact…" : startChat ? prompt : nil,
                              selected: pending) {
                if pending { ProgressView() }
                else { BotBadge(icon: bot.avatar?.rawValue, live: true) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(pending ? .isSelected : [])
        .accessibilityIdentifier((exactResult ? "exact-" : "candidate-") + bot.bot.rawValue)
        .disabled(looking || (startChat && bot.standingThread == nil))
    }

    private var choices: [DirectoryContact] {
        guard startChat else { return host.candidates(in: bots) }
        func rank(_ row: DirectoryContact) -> Int {
            if row.standingThread == nil { return 2 }
            return row.botName == "chief" ? 0 : 1
        }
        return bots.sorted { rank($0) < rank($1) }
    }

    private func follow() async {
        showingTasks = false
        status = "Connecting…"
        failure = nil
        threadFailure = nil
        client = nil
        role = nil
        bots = []
        do {
            let connection = try await directory.route.connect(host.credentials)
            defer { Task { await connection.close() } }
            guard !Task.isCancelled else { return }
            guard host.accepts(await connection.hello) else { failure = .identity; return }
            role = await connection.hello?.role
            client = connection
            for await change in await connection.statusUpdates() {
                guard !Task.isCancelled, client === connection else { return }
                showingTasks = false
                bots = []
                exact = nil
                lookupIssue = nil
                role = nil
                serverAvatar = nil
                switch change {
                case .connecting: status = "Reconnecting…"
                case .disconnected(let error):
                    failure = error.needsPairing ? .describe(error) : .stale
                    if error.needsPairing { return }
                case .connected(let hello):
                    guard host.accepts(hello) else { throw Issue.identity }
                    status = "Loading contacts…"
                    let result: ContactDirectory
                    if let contact {
                        guard let address = contact.address else { throw Issue.privateAddress }
                        result = try await connection.contactDirectory(address: address)
                    } else {
                        result = try await connection.contactDirectory()
                    }
                    guard !Task.isCancelled, client === connection else { return }
                    guard case .available(let rows) = result else { throw Issue.unsupported }
                    if let contact {
                        guard let row = rows.first else { throw Issue.privateAddress }
                        guard row.key == contact.key else { throw Issue.changedBot }
                    }
                    role = hello.role
                    bots = rows
                    failure = nil
                    status = ""
                }
            }
        } catch { if !Task.isCancelled { failure = .describe(error) } }
    }
}
