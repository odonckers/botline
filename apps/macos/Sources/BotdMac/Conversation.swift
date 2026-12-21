import BotlineUI
import SwiftUI
import BotdClient

@MainActor @Observable
final class Conversation {
    let id: Wire.ThreadId
    let client: Client
    var draft = ""
    var sending = false
    #if DEBUG
    private(set) var sendCalls = 0
    #endif
    var problem: Problem?
    var thread: ThreadState?
    var live = false
    @ObservationIgnored private var watch: Task<Void, Never>?

    private weak var session: Session?
    private let contact: DirectoryContact?
    var recipient: String { contact?.friendlyName ?? "Assistant" }
    var preview: String? {
        for item in (thread?.stream.thread?.items ?? []).reversed() {
            if case .assistantMessage(let reply) = item.content.harness { return String(reply.text.prefix(90)) }
            if let user = item.content.userMessage { return "You · " + String(user.text.prefix(90)) }
        }
        return nil
    }
    var isContact: Bool { contact != nil }
    func matches(_ rows: [DirectoryContact]) -> Bool { contact.map(rows.contains) ?? false }
    init(_ id: Wire.ThreadId, client: Client, session: Session) {
        self.session = session
        contact = session.contacts.first { $0.standingThread == id }
        self.id = id
        self.client = client
    }

    func follow() {
        guard watch == nil else { return }
        watch = Task { [weak self, client, id] in
            let view: LiveView<ThreadState>
            do {
                if let row = self?.contact {
                    view = try await client.subscribeContact(row)
                } else {
                    view = await client.thread(id)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.problem = Problem("Bot unavailable", "Refresh contacts and check this bot’s address.", "contact_open", cause: error)
                self?.watch = nil
                return
            }
            defer { view.close() }
            for await update in view.updates {
                guard let self, !Task.isCancelled else { return }
                thread = update.value
                live = update.sync == .live
                if update.error != nil { problem = Problem("Conversation unavailable", "Reconnect to reload the conversation.", "thread_subscription") }
            }
        }
    }

    func pause() {
        watch?.cancel()
        watch = nil
        thread = nil
        live = false
    }

    deinit { watch?.cancel() }

    func send() {
        let text = draft
        guard live, !sending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        sending = true
        problem = nil
        Task {
            defer { sending = false }
            do {
                guard await client.hello?.role == .operator,
                      session?.canSend(id, bot: contact?.bot, on: client) == true else {
                    problem = Problem("Message not sent", "Check the conversation and your access before trying again.", "stale_target")
                    return
                }
                if let contact {
                    guard try await client.contactThread(contact) == id, session?.client === client,
                          session?.liveContact(contact.bot) == contact, live else {
                        throw BotdError(.unavailable, "Selection changed")
                    }
                }
                #if DEBUG
                sendCalls += 1
                #endif
                _ = try await client.sendMessage(text, to: id)
                if draft == text { draft = "" }
            } catch {
                if (error as? BotdError)?.code == .outcomeUnknown {
                    problem = Problem("Delivery uncertain", "Check the conversation before sending again to avoid a duplicate.", "delivery_unknown", cause: error)
                } else {
                    problem = Problem("Message not sent", "Your draft is here while you check the connection.", "send", cause: error)
                }
            }
        }
    }
}

struct Transcript: View {
    @Bindable var chat: Conversation
    let session: Session
    var compact = false
    private var inset: CGFloat { compact ? 15 : 28 }

    var body: some View {
        VStack(spacing: 0) {
            if !chat.live && chat.problem == nil {
                Text(chat.thread == nil ? "Loading conversation…" : "Offline · Showing last known messages")
                    .font(.callout).foregroundStyle(.secondary).padding(8)
            }
            if chat.thread?.stream.thread?.decisions?.contains(.open) == true {
                Label("Awaiting a decision", systemImage: "exclamationmark.bubble")
                    .font(.callout.weight(.medium)).padding(8)
            }
            if let thread = chat.thread, thread.stream.thread?.items.isEmpty == true && thread.streaming.isEmpty {
                VStack(spacing: 14) {
                    if let row = session.contacts.first(where: { $0.standingThread == chat.id }) {
                        BotFace(style: row.avatar.flatMap { AvatarStyle(rawValue: $0.rawValue) }, online: chat.live)
                            .scaleEffect(1.25)
                    }
                    Text(session.canWrite ? "Start a conversation with " + chat.recipient : "No messages yet")
                        .multilineTextAlignment(.center).padding(.horizontal)
                        .font(.title2.weight(.medium))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: compact ? 15 : 22) {
                        if let thread = chat.thread {
                            ForEach(thread.stream.thread?.items ?? [], id: \.id) { item in
                                if let user = item.content.userMessage {
                                    MessageLine(author: "You", text: user.text, outgoing: true, compact: compact)
                                } else if case .assistantMessage(let reply) = item.content.harness {
                                    MessageLine(author: chat.recipient, text: reply.text, outgoing: false, compact: compact)
                                } else if let kind = item.content.harness {
                                    ActivityRow(content: kind, status: item.outcome?.status)
                                }
                            }
                            if !thread.streaming.isEmpty {
                                ForEach(thread.streaming.filter { $0.channel == .assistantText }, id: \.item) { delta in
                                    MessageLine(author: chat.recipient, text: delta.text, outgoing: false, compact: compact)
                                }
                                DisclosureGroup("Responding…") {
                                    ForEach(thread.streaming, id: \.self) { delta in
                                        Text(delta.channel == .assistantText ? "Writing reply" :
                                            delta.channel == .commandOutput ? "Receiving command output" : "Processing")
                                    }
                                }.font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: BotlineTheme.readingWidth, alignment: .leading)
                    .frame(maxWidth: .infinity).padding(.horizontal, inset)
                    .padding(.vertical, compact ? 15 : 24).textSelection(.enabled)
                }.defaultScrollAnchor(.bottom)
            }
            if let problem = chat.problem { ProblemView(problem: problem).padding(8) }
            MessageComposer(chat: chat, session: session, compact: compact)
                .frame(maxWidth: 680).padding(.horizontal, compact ? 12 : 22)
                .padding(.top, 8).padding(.bottom, compact ? 12 : 18)
        }
    }
}

private struct ActivityRow: View {
    let content: Wire.HarnessContent
    let status: Wire.ClosedStatus?
    var title: String {
        switch content {
        case .command: return "Command"
        case .fileChange: return "File changes"
        case .plan: return "Plan"
        case .tool: return "Tool"
        default: return "Activity"
        }
    }
    var state: String {
        switch status {
        case nil: return "In progress"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .interrupted: return "Interrupted"
        default: return "Ended"
        }
    }
    var body: some View {
        DisclosureGroup {
            switch content {
            case .fileChange(let change): Text("Files changed · " + String(change.files.count))
            case .plan: Text("Plan · " + state)
            default: Text(status == nil ? "Waiting for a result" : "Status · " + state)
            }
        } label: {
            Label(status == .failed || status == .interrupted ? title + " · " + state : title,
                  systemImage: status == .failed ? "exclamationmark.triangle" : "list.bullet")
        }.font(.callout).foregroundStyle(status == .failed ? Color.primary : .secondary)
    }
}

private struct MessageComposer: View {
    @Bindable var chat: Conversation
    let session: Session
    let compact: Bool
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 15
    private var ready: Bool {
        session.canWrite && chat.live && !chat.sending &&
            !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private func submit() {
        guard ready else { return }
        chat.send()
        focused = true
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: BotlineTheme.related) {
            if let row = session.contacts.first(where: { $0.standingThread == chat.id }) {
                Menu {
                    Button("Copy address", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(row.address, forType: .string)
                    }
                    if row.key != nil {
                        Button(session.isSaved(row) ? "Remove from saved contacts" : "Save contact",
                               systemImage: session.isSaved(row) ? "star.slash" : "star") {
                            Task { await session.toggle(row) }
                        }.disabled(session.storageProblem != nil || session.savingContact)
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.bold())
                        .frame(width: 30, height: 32).contentShape(Rectangle())
                }.menuStyle(.button).buttonStyle(BotlineButtonStyle(.icon)).menuIndicator(.hidden)
                    .frame(width: 32, height: 32).accessibilityLabel("Contact actions").help("Contact actions")
            }
            TextField(session.canWrite ? "Message " + chat.recipient : "Read only", text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: compact ? size * 0.94 : size))
                .lineLimit(1...(compact ? 3 : 5)).focused($focused)
                .padding(.vertical, 7).disabled(!session.canWrite)
                .onSubmit(submit)
            Button(action: submit) {
                Image(systemName: "arrow.up").font(.body.bold())
            }.botlineButton(.primaryIcon, loading: chat.sending)
                .accessibilityLabel("Send").help("Send (⌘Return)")
                .keyboardShortcut(.return, modifiers: .command).disabled(!ready)
        }
        .botlineComposer(focused: focused)
        .onAppear { focused = compact && session.canWrite }
    }
}
