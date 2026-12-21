import SwiftUI
import BotdClient

@MainActor @Observable
final class Session {
    var loadHost: () throws -> Credentials? = Host.load
    var saveHost: (Credentials) throws -> Void = Host.save
    var alias = ""
    private(set) var binding: HostBinding?
    enum Page { case welcome, local, remote }
    enum Route: String { case external, managed, remote }
    var setup: Page? = .welcome
    var editor: BotEdit?
    var editDrafts: [Wire.BotId: RemoteEdit] = [:]
    var remoteEdit: RemoteEdit?
    var showingRemote = false
    let service: ManagedServer
    var status = "Not connected"
    var needsProfile = false
    var error: Problem?
    var interruption: Problem?
    var remoteInput = ""
    var pairingInput = ""
    var source = "Local"
    private(set) var route: Route?
    private var retryHost: Credentials?
    func start() {
        switch defaults.string(forKey: "selectedRoute").flatMap(Route.init(rawValue:)) {
        case .remote: connect()
        case .external: connect(local: true)
        case .managed: connect(managed: true)
        case nil: setup = .welcome
        }
    }
    func retry() {
        switch route {
        case .remote:
            if let retryHost { connect(existing: retryHost) }
            else { setup = .remote }
        case .external: connect(local: true)
        case .managed: connect(managed: true)
        case nil: setup = .local
        }
    }
    var client: Client?
    var shell: Wire.ShellSnapshot?
    var inventory: LiveView<Wire.ShellSnapshot>?
    var shellSync: Sync = .syncing
    var directory: ContactDirectory?
    var lookupProblem: Problem?
    var exact: DirectoryContact?
    var address = ""
    var finding = false
    private var generation = UUID()
    private var fetch: Task<Void, Never>?
    private var chiefs: [HostBinding: Wire.BotId] = [:]
    var readSaved: () throws -> Data? = Host.loadContacts
    var writeSaved: (Data) throws -> Void = Host.saveContacts
    var saved: [SavedContact] = []
    var savingContact = false
    let directoryProblem = Problem("Contact lookup unavailable", "This server needs an update for bot lookup. You can still open existing sessions.", "server_directory_unsupported")
    var storageProblem: Problem?
    private let defaults: UserDefaults
    private static let savedKey = "savedContacts.v1"

    init(defaults: UserDefaults = .standard, service: ManagedServer? = nil) {
        self.service = service ?? .preview()
        self.defaults = defaults
    }

    func restoreContacts() {
        saved = []
        storageProblem = nil
        guard binding?.certificate != nil else { return }
        do {
            if let data = try readSaved() {
                saved = try JSONDecoder().decode([SavedContact].self, from: data)
            } else if let data = defaults.data(forKey: Self.savedKey) {
                saved = try JSONDecoder().decode(Set<ContactKey>.self, from: data).map {
                    SavedContact(key: $0, address: nil, log: nil)
                }
            }
        } catch { storageProblem = Problem("Contacts unavailable", "Check access to saved contacts before making changes.", "contact_read", cause: error) }
    }

    #if DEBUG
    func reloadedKeys() -> Set<ContactKey> {
        restoreContacts()
        return Set(saved.map(\.key))
    }
    #endif

    var role: Wire.Role?
    var canWrite: Bool { role == .operator && status == "Connected" }
    var selection: Wire.ThreadId? { didSet { refreshChats() } }
    var quick: Wire.ThreadId? { didSet { refreshChats() } }
    var chats: [Wire.ThreadId: Conversation] = [:]

    private var pendingDrafts: [HostBinding: [Wire.ThreadId: String]] = [:]

    private func retainDrafts() {
        guard let binding else { return }
        for (id, chat) in chats where !chat.draft.isEmpty {
            pendingDrafts[binding, default: [:]][id] = chat.draft
        }
    }

    private func refreshChats() {
        guard let client else { return }
        let active = Set([selection, quick].compactMap { $0 })
        for (id, chat) in chats where !active.contains(id) {
            chat.pause()
            if chat.draft.isEmpty && !chat.sending { chats[id] = nil }
        }
        for id in active {
            if chats[id] == nil {
                let chat = Conversation(id, client: client, session: self)
                if let binding { chat.draft = pendingDrafts[binding]?.removeValue(forKey: id) ?? "" }
                chats[id] = chat
            }
            chats[id]?.follow()
        }
    }

    var owned: PrivateServer?
    private var connection: Task<Void, Never>?

    static var socket: String {
        LocalSocket.external(environment: ProcessInfo.processInfo.environment, home: NSHomeDirectory())
    }

    func connect(local: Bool = false, pairing: String? = nil, executable: URL? = nil,
                 existing: Credentials? = nil, expected: Endpoint? = nil, managed: Bool = false) {
        guard owned == nil else { return }
        retainDrafts()
        invalidateDirectory()
        connection?.cancel()
        if route == .managed { service.health = .offline }
        needsProfile = false
        route = executable != nil ? nil : managed ? .managed : local ? .external : .remote
        editor = nil
        showingRemote = false
        remoteEdit = nil
        editDrafts.removeAll()
        setup = nil
        retryHost = nil
        inventory = nil
        binding = nil
        client = nil
        shell = nil
        shellSync = .syncing
        selection = nil
        quick = nil
        role = nil
        chats = [:]
        error = nil
        interruption = nil
        status = "Connecting…"
        source = "Local"
        connection = Task { [self] in
            do {
                try Task.checkCancellation()
                let next: Client
                var paired: Credentials?
                if let executable {
                    source = "Temporary session"
                    let server = try PrivateServer(executable)
                    owned = server
                    server.process.terminationHandler = { [weak self, weak server] process in
                        Task { @MainActor in
                            guard let self, let server, self.owned === server else { return }
                            self.fail(Problem("Temporary server stopped", "Check the executable and PostgreSQL installation, then choose the server again.", "botd_exit_\(process.terminationStatus)"))
                        }
                    }
                    next = try await server.ready()
                } else if managed {
                    source = "Managed by Botline"
                    service.refresh()
                    guard service.check == .compatible, service.status == .enabled else { throw BotdError(.unreachable, service.stateLabel) }
                    service.health = .waiting
                    for _ in 0..<200 where !FileManager.default.fileExists(atPath: service.socket) {
                        try await Task.sleep(for: .milliseconds(100))
                    }
                    next = try await Client.connect(socketPath: LocalSocket.checked(service.socket))
                } else if local {
                    source = "External · This Mac"
                    next = try await Client.connect(socketPath: LocalSocket.checked(Self.socket))
                } else {
                    source = "Remote server"
                    let host: Credentials
                    if let pairing {
                        let uri = try Endpoint.pairing(pairing, matching: expected)
                        host = try await Client.pair(uri, deviceName: "Botline Mac")
                    } else if let stored = try existing ?? loadHost() {
                        host = stored
                    } else {
                        fail(Problem("No saved pairing", "Enter the server address or a pairing link to connect.", "missing_pairing", pair: true))
                        return
                    }
                    try Task.checkCancellation()
                    paired = host
                    retryHost = host
                    source = host.host
                    next = try await Client.connect(host)
                }
                defer { Task { await next.close() } }
                try Task.checkCancellation()
                let hello = await next.hello
                try Task.checkCancellation()
                guard let hello else { throw BotdError(.closed, "Missing server identity.") }
                if pairing != nil, let paired {
                    do { try saveHost(paired) }
                    catch {
                        fail(Problem("Couldn’t save pairing", "Check Keychain access before pairing again.", "keychain_write", cause: error, pair: true))
                        return
                    }
                }
                remoteInput = ""
                pairingInput = ""
                if let route { defaults.set(route.rawValue, forKey: "selectedRoute") }
                binding = HostBinding(log: hello.logID, certificate: paired?.fingerprint, device: paired?.device)
                restoreContacts()
                alias = hello.server
                client = next
                let monitor = Task {
                    for await state in await next.statusUpdates() {
                        guard !Task.isCancelled, self.client === next else { return }
                        switch state {
                        case .connecting: invalidateDirectory(); status = "Reconnecting…"
                        case .connected(let current):
                            guard binding?.log == current.logID else {
                                fail(Problem("Server identity changed", "Verify the server before reconnecting.", "log_changed", pair: true))
                                return
                            }
                            alias = current.server
                            role = current.role
                            interruption = nil
                            status = "Connected"
                            reloadDirectory()
                        case .disconnected(let reason):
                            let problem = Problem.connection(reason, route: route)
                            if reason.needsPairing { fail(problem); return }
                            invalidateDirectory()
                            if route == .managed { service.health = .offline }
                            status = "Offline"
                            interruption = problem
                        }
                    }
                }
                defer { monitor.cancel() }
                let list = await next.shell()
                defer { list.close() }
                try Task.checkCancellation()
                inventory = list
                for await update in list.updates {
                    try Task.checkCancellation()
                    if update.error != nil { fail(Problem("Contacts unavailable", "Reconnect to refresh the server’s bot list.", "shell_subscription")); return }
                    shellSync = update.sync
                    if let snapshot = update.value, update.sync == .live {
                        shell = snapshot
                        if route == .managed, service.health != .ready {
                            let info = try await next.describeServer()
                            try Task.checkCancellation()
                            guard self.client === next else { return }
                            needsProfile = info.profiles.isEmpty
                            service.health = .ready
                            service.problem = nil
                        }
                        chooseChief()
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                fail(Problem.connection(error, route: route))
            }
        }
    }

    private func invalidateDirectory() {
        generation = UUID()
        fetch?.cancel()
        retainDrafts()
        for (id, chat) in chats.filter({ $0.value.isContact }) {
            chat.pause()
            if selection == id { selection = nil }
            if quick == id { quick = nil }
            chats[id] = nil
        }
        directory = nil
        lookupProblem = nil
        exact = nil
        address = ""
        finding = false
    }

    func reloadDirectory() {
        guard let client, status == "Connected" else { return }
        fetch?.cancel()
        let current = generation
        fetch = Task {
            do {
                let answer = try await client.contactDirectory()
                guard !Task.isCancelled, current == generation, client === self.client else { return }
                if let previous = exact {
                    let resolved = try await client.contactDirectory(address: previous.address)
                    guard !Task.isCancelled, current == generation, client === self.client else { return }
                    if exact == previous {
                        if case .available(let rows) = answer,
                           !rows.contains(where: { $0.bot == previous.bot || $0.address == previous.address }),
                           case .available(let matches) = resolved, matches.count == 1,
                           let refreshed = matches.first, refreshed.bot == previous.bot,
                           refreshed.key == previous.key, refreshed.address == previous.address,
                           refreshed.standingThread == previous.standingThread, refreshed.role == previous.role {
                            exact = refreshed
                        } else { exact = nil }
                    }
                }
                directory = answer
                lookupProblem = nil
                for (id, chat) in chats where chat.isContact && !chat.matches(contacts) {
                    retainDrafts()
                    chat.pause()
                    if selection == id { selection = nil }
                    if quick == id { quick = nil }
                    chats[id] = nil
                }
                chooseChief()
                for id in [quick, selection].compactMap({ $0 }) where chats[id]?.isContact == true {
                    chats[id]?.follow()
                }
            } catch {
                guard !Task.isCancelled, current == generation else { return }
                let input = address
                invalidateDirectory()
                address = input
                lookupProblem = Problem("Couldn’t load bots", "Try refreshing the list on this server.", "directory", cause: error)
            }
        }
    }

    func openLocalName() async {
        guard route == .managed, service.health == .ready, !finding else { return }
        let name = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !name.contains("@") { address = name + "@" + alias }
        await findBot()
    }

    func findBot(matching savedContact: SavedContact? = nil) async {
        guard !finding, let client, status == "Connected", case .available = directory else { return }
        if let savedContact {
            guard savedContact.belongs(to: binding), let target = savedContact.address else { return }
            address = target
        }
        let requested = address
        let current = generation
        finding = true
        lookupProblem = nil
        defer { if current == generation { finding = false } }
        do {
            let response = try await client.contactDirectory(address: requested)
            guard current == generation, requested == address, client === self.client else { return }
            guard case .available(let rows) = response, let row = rows.first, let thread = row.standingThread,
                  !publicRows.contains(where: { $0.bot == row.bot && $0 != row || $0.address == row.address && $0 != row }) else {
                lookupProblem = Problem("Bot unavailable", "Check the full address and your access to this conversation.", "address_unavailable")
                return
            }
            if let savedContact, !savedContact.matches(row, on: binding) || !saved.contains(savedContact) {
                lookupProblem = Problem("Bot identity changed", "Verify the saved address and add the intended bot separately.", "saved_identity")
                return
            }
            if let previous = exact, previous.address == requested, previous.bot != row.bot {
                lookupProblem = Problem("Bot identity changed", "Refresh the list and confirm the new bot before opening it.", "identity_changed")
                return
            }
            if let previous = exact, previous != row, let id = previous.standingThread {
                retainDrafts()
                chats[id]?.pause()
                chats[id] = nil
                if quick == id { quick = nil }
            }
            exact = publicRows.contains(row) ? nil : row
            selection = thread
            address = ""
        } catch {
            guard current == generation, requested == address else { return }
            lookupProblem = Problem("Couldn’t look up this bot", "Enter the exact bot@server address and try again.", "address_lookup", cause: error)
        }
    }

    private func chooseChief() {
        guard let binding, shellSync == .live, status == "Connected", quick == nil,
              let id = Self.preferredChief(known: chiefs[binding], authorized: publicRows.map { ($0.bot, $0.name) })
        else { return }
        chiefs[binding] = id
        quick = liveContact(id)?.standingThread
        if selection == nil { selection = quick }
    }

    nonisolated static func preferredChief(known: Wire.BotId?, authorized: [(Wire.BotId, String)]) -> Wire.BotId? {
        let matches = authorized.filter { id, name in known.map { id == $0 } ?? (name == "chief") }
        return matches.count == 1 ? matches.first?.0 : nil
    }

    func fail(_ message: Problem) {
        retainDrafts()
        invalidateDirectory()
        connection?.cancel()
        owned?.process.terminationHandler = nil
        owned?.stop()
        owned = nil
        inventory = nil
        binding = nil
        client = nil
        shell = nil
        role = nil
        chats = [:]
        quick = nil
        selection = nil
        if route == .managed {
            service.health = .failed
            service.problem = message
        }
        status = "Disconnected"
        interruption = nil
        error = message
    }
}
