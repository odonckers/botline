import SwiftUI
import BotlineUI
import BotdClient

struct Conversation: View {
    let transcript: ThreadState
    let name: String
    let icon: String?
    let live: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric private var leading = 4.0

    var body: some View {
        let items = transcript.stream.thread?.items ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(items, id: \.id) { item in
                    if let message = item.content.userMessage {
                        Text(verbatim: message.text)
                            .lineSpacing(leading / 2)
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            .foregroundStyle(BotlineTheme.onSolid(in: scheme))
                            .background(BotlineTheme.solid(in: scheme), in: RoundedRectangle(cornerRadius: 21))
                            .overlay {
                                if contrast == .increased {
                                    RoundedRectangle(cornerRadius: 21).stroke(.secondary)
                                }
                            }
                            .padding(.leading, type.isAccessibilitySize ? 12 : 42)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .accessibilityLabel("You, \(message.text)")
                    } else if case .assistantMessage(let message) = item.content.harness {
                        reply(message.text)
                    } else if let action = item.content.harness {
                        ActivityLine(content: action, outcome: item.outcome)
                    }
                }
                ForEach(transcript.streaming.filter { $0.channel == .assistantText }, id: \.item) { delta in
                    reply(delta.text)
                }
                if !transcript.streaming.isEmpty && live {
                    let replying = transcript.streaming.contains { $0.channel == .assistantText }
                    DisclosureGroup {
                        Text(replying
                             ? "Receiving text from \(name)." : "Receiving activity from \(name).")
                    } label: {
                        Label(replying ? "Replying" : "Activity", systemImage: "waveform")
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(minHeight: BotlineTheme.target)
                }
            }
            .frame(maxWidth: BotlineTheme.readingWidth, alignment: .leading)
            .padding(.horizontal, BotlineTheme.inset).padding(.vertical, BotlineTheme.gap)
            .textSelection(.enabled)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if transcript.stream.thread?.items.isEmpty == true && transcript.streaming.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("Talk to " + name)
                    } icon: {
                        BotBadge(icon: icon, live: live).scaleEffect(1.6).padding(12)
                    }
                } description: {
                    Text("No messages yet")
                }
            }
        }
    }

    private func reply(_ text: String) -> some View {
        Text(verbatim: text)
            .lineSpacing(leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("\(name), \(text)")
    }
}

private struct ActivityLine: View {
    let content: Wire.HarnessContent
    let outcome: Wire.ItemOutcome?

    private var title: String {
        switch content {
        case .command: "Command"
        case .fileChange: "File changes"
        case .plan: "Plan"
        case .tool: "Tool"
        default: "Activity"
        }
    }

    private var status: String {
        switch outcome?.status {
        case .completed: "Completed"
        case .failed: "Failed"
        case .interrupted: "Interrupted"
        default: "No final status"
        }
    }

    var body: some View {
        DisclosureGroup {
            if case .command(let result) = outcome?.result, let code = result.exitCode {
                Text("Exit code: \(code)")
            } else if case .fileChange(let change) = content {
                Text("Files affected: \(change.files.count)")
            } else {
                Text(status)
            }
        } label: {
            Label(outcome?.status == .failed ? title + " failed" : title, systemImage: "list.bullet")
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .frame(minHeight: BotlineTheme.target)
    }
}

struct Composer: View {
    let client: Client
    let thread: Wire.ThreadId
    let host: Host
    let selection: DirectoryContact
    let live: Bool
    let name: String
    let openProfile: () -> Void
    let openSettings: () -> Void
    @Binding var draft: String
    @Environment(\.dynamicTypeSize) private var type
    @FocusState private var composing: Bool
    @State private var sending = false
    @State private var problem: Issue?

    var body: some View {
        VStack(alignment: .leading, spacing: BotlineTheme.related) {
            if let problem { ScrollView { ProblemView(issue: problem) }.frame(maxHeight: 240) }
            HStack(alignment: .bottom, spacing: BotlineTheme.related) {
                Menu {
                    Button("View profile", systemImage: "person.crop.circle", action: openProfile)
                    if live {
                        Button("Bot settings", systemImage: "slider.horizontal.3", action: openSettings)
                    }
                    if composing {
                        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { composing = false }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: BotlineTheme.target, height: BotlineTheme.target)
                }
                .buttonStyle(BotlineButtonStyle(.icon))
                .accessibilityLabel("Conversation options")
                .padding(.bottom, BotlineTheme.small)

                HStack(alignment: .bottom, spacing: 2) {
                    TextField("Message " + name, text: $draft, axis: .vertical)
                        .lineLimit(1...(type.isAccessibilitySize ? 2 : 5))
                        .focused($composing)
                        .accessibilityLabel("Message " + name)
                        .accessibilityIdentifier("composer")
                        .padding(.leading, BotlineTheme.gap)
                        .padding(.vertical, BotlineTheme.related)
                        .frame(minHeight: BotlineTheme.target)
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.body.bold()).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                    .botlineButton(.primaryIcon, loading: sending)
                    .accessibilityLabel(sending ? "Sending message" : "Send message")
                    .disabled(!live || draft.trimmed.isEmpty || sending)
                }
                .botlineComposer(focused: composing)
            }
        }
        .frame(maxWidth: BotlineTheme.readingWidth).padding(.horizontal, BotlineTheme.inset).padding(.vertical, BotlineTheme.related)
        .frame(maxWidth: .infinity)
    }

    private func send() {
        guard live, !sending, !draft.trimmed.isEmpty else { return }
        let message = draft
        sending = true
        AccessibilityNotification.Announcement("Sending message").post()
        problem = nil
        Task {
            defer { sending = false }
            guard case .connected(let hello) = await client.status,
                  host.accepts(hello), hello.role == .operator else {
                problem = .permission
                return
            }
            do {
                guard try await client.contactThread(selection) == thread else { throw Issue.changedBot }
                _ = try await client.sendMessage(message, to: thread)
                if draft == message { draft = "" }
            } catch { problem = .describe(error) }
        }
    }
}
