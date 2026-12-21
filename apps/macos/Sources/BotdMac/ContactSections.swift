import BotlineUI
import SwiftUI
import BotdClient

// Live selection also scopes transient rows to their client.
struct HostBinding: Hashable {
    let log: Wire.LogId
    let certificate: String?
    let device: Wire.DeviceName?
}

enum SidebarKey: Hashable {
    case bot(HostBinding, Wire.BotId)
    case thread(HostBinding, Wire.ThreadId)
}

extension Wire.BotSummary {
    var friendlyName: String { name.prefix(1).uppercased() + name.dropFirst() }
}

extension DirectoryContact {
    var name: String { String(address.prefix { $0 != "@" }) }
    var friendlyName: String { name.prefix(1).uppercased() + name.dropFirst() }
}

extension Session {
    var localManagement: [Wire.BotSummary] {
        guard status == "Connected", role == .operator, binding != nil, binding?.certificate == nil,
              route != .remote, let inventory, !inventory.isClosed, inventory.state.sync == .live else { return [] }
        return shell?.bots ?? []
    }

    var publicRows: [DirectoryContact] {
        guard status == "Connected", case .available(let rows) = directory else { return [] }
        return rows
    }

    var contacts: [DirectoryContact] {
        guard status == "Connected" else { return [] }
        return publicRows + (exact.map { [$0] } ?? [])
    }

    func liveContact(_ id: Wire.BotId) -> DirectoryContact? {
        contacts.first { $0.bot == id }
    }

    func canSend(_ id: Wire.ThreadId, bot: Wire.BotId?, on connection: Client) -> Bool {
        guard canWrite, connection === client, let inventory, !inventory.isClosed else { return false }
        let state = inventory.state
        guard state.sync == .live else { return false }
        if let bot { return liveContact(bot)?.standingThread == id }
        return state.value?.threads.contains { $0.id == id && !$0.archived && $0.bot == nil } == true
    }

    var location: String {
        switch alias.lowercased() {
        case "nas": return "NAS"
        case "macbook": return "MacBook"
        default: return alias.prefix(1).uppercased() + alias.dropFirst()
        }
    }

    func title(for thread: Wire.ThreadId) -> String {
        if let bot = contacts.first(where: { $0.standingThread == thread }) {
            return bot.friendlyName
        }
        return shell?.threads.first(where: { $0.id == thread })?.title ?? "Conversation"
    }

    var sidebarSelection: SidebarKey? {
        get {
            guard let binding, let selection else { return nil }
            if let bot = contacts.first(where: { $0.standingThread == selection }) {
                return .bot(binding, bot.bot)
            }
            return .thread(binding, selection)
        }
        set {
            switch newValue {
            case .bot(let host, let id):
                guard host == binding, status == "Connected",
                      let thread = liveContact(id)?.standingThread else { return }
                selection = thread
            case .thread(let host, let id):
                guard host == binding, shell?.threads.contains(where: { $0.id == id && $0.bot == nil }) == true else { return }
                selection = id
            case nil: break // A list refresh can transiently clear the highlighted row.
            }
        }
    }
}

struct ContactSections: View {
    @Bindable var session: Session

    let query: String
    func matches(_ name: String) -> Bool { query.isEmpty || name.localizedCaseInsensitiveContains(query) }
    var body: some View {
        if let binding = session.binding {
            let rows = session.contacts
            if session.directory == .unsupported {
                Label("Directory unavailable", systemImage: "person.crop.circle.badge.questionmark")
            }
            if let issue = session.lookupProblem { ProblemView(problem: issue) }
            if let exact = session.exact, !session.isSaved(exact) {
                Section("Direct · " + session.location) { entries([exact], binding) }
            }
            let saved = rows.filter(session.isSaved)
            let pending = session.saved.filter { item in
                item.belongs(to: binding) && item.address != nil && !saved.contains { item.matches($0, on: binding) }
            }
            let reachable = session.publicRows.filter { !session.isSaved($0) }.sorted {
                if ($0.standingThread == session.quick) != ($1.standingThread == session.quick) {
                    return $0.standingThread == session.quick
                }
                return $0.friendlyName.localizedStandardCompare($1.friendlyName) == .orderedAscending
            }
            if !saved.isEmpty || !pending.isEmpty {
                Section("Saved · " + session.location) {
                    entries(saved, binding)
                    ForEach(pending.filter { matches($0.friendlyName) }, id: \.key) { item in
                        HStack {
                            Button(item.friendlyName) { Task { await session.findBot(matching: item) } }
                                .disabled(session.finding || session.directory == .unsupported)
                                .accessibilityHint("Verify the saved address and open the conversation")
                            Spacer()
                            Button("Remove from saved contacts", systemImage: "star.fill") { session.remove(item) }
                                .labelStyle(.iconOnly).disabled(session.savingContact)
                        }.buttonStyle(.borderless)
                    }
                }
            }
            if !reachable.isEmpty {
                Section(session.location) { entries(reachable, binding) }
            }
            if !session.localManagement.isEmpty, let client = session.client {
                Section {
                    Menu {
                        ForEach(session.localManagement, id: \.id) { bot in
                            Button(bot.friendlyName) { session.editor = BotEdit(bot, client: client) }
                        }
                    } label: {
                        Label {
                            Text("Bot Settings")
                        } icon: {
                            Image(systemName: "slider.horizontal.3")
                                .symbolRenderingMode(.monochrome)
                                .foregroundStyle(BotlineTheme.ink)
                                .accessibilityHidden(true)
                        }
                    }.menuStyle(.button).buttonStyle(BotlineButtonStyle(.quiet))
                }
            }
            if let problem = session.storageProblem {
                ProblemView(problem: problem)
                Button("Reload saved contacts") { session.restoreContacts() }
            }
        }
    }

    @ViewBuilder
    func entries(_ rows: [DirectoryContact], _ binding: HostBinding) -> some View {
        ForEach(rows.filter { matches($0.friendlyName) }, id: \.bot) { row in
            Group {
                HStack {
                    let preview = row.standingThread.flatMap { session.chats[$0]?.preview }
                        ?? session.localManagement.first(where: { $0.id == row.bot })?.description
                    BotlineContactRow(title: row.friendlyName, subtitle: preview,
                                      selected: session.sidebarSelection == .bot(binding, row.bot)) {
                        BotFace(style: row.avatar.flatMap { AvatarStyle(rawValue: $0.rawValue) }, online: session.status == "Connected")
                    }.accessibilityHint("On " + session.location)
                    if row.key != nil {
                        let saved = session.isSaved(row)
                        Button(saved ? "Remove from saved contacts" : "Save contact",
                               systemImage: saved ? "star.fill" : "star") { Task { await session.toggle(row) } }
                            .buttonStyle(.borderless).labelStyle(.iconOnly)
                            .disabled(session.storageProblem != nil || session.savingContact)
                    }
                }
                .tag(SidebarKey.bot(binding, row.bot))
                .disabled(row.standingThread == nil)
                .contextMenu {
                    if let client = session.client, let bot = session.localManagement.first(where: { $0.id == row.bot }) {
                        Button("Bot Settings…") { session.editor = BotEdit(bot, client: client) }
                    }
                    Button("Copy address") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(row.address, forType: .string)
                    }
                }
            }
        }
    }
}
