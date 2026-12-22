import BotdClient
import SwiftUI

private enum TaskRoute: Hashable {
    case task(Wire.TaskId)
    case worker(Wire.TaskId, Wire.ThreadId)
}

struct TaskBrowser: View {
    let client: Client
    let host: Host
    let bot: Wire.BotId
    let standing: Wire.ThreadId
    let name: String
    let icon: String?

    @Binding var answered: Set<Wire.RequestId>
    @State private var inventory: LiveView<Wire.ShellSnapshot>?
    @Environment(\.dismiss) private var dismiss
    @State private var board: TaskBoard?
    @State private var path: [TaskRoute] = []
    @State private var loading = true
    @State private var attempt = 0

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let board {
                    if board.tasks.isEmpty {
                        ContentUnavailableView("No tasks", systemImage: "checklist",
                            description: Text("Tasks for \(name) will appear here."))
                    } else {
                        List(board.tasks, id: \.id) { task in
                            NavigationLink(value: TaskRoute.task(task.id)) {
                                TaskLine(task: task)
                            }
                            .accessibilityIdentifier("task-" + task.id.rawValue)
                        }
                    }
                } else if loading {
                    ProgressView("Loading tasks…")
                } else {
                    ContentUnavailableView {
                        Label("Tasks unavailable", systemImage: "checklist")
                    } description: {
                        Text("Check your connection and operator access on this host.")
                    } actions: {
                        Button("Retry") { attempt += 1 }
                    }
                }
            }
            .navigationTitle("Tasks")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(for: TaskRoute.self) { route in
                switch route {
                case .task(let id):
                    if let task = board?.task(id) {
                        List {
                            Section { TaskLine(task: task) }
                            Section("Threads") {
                                if task.threads.isEmpty {
                                    Text("No worker threads yet").foregroundStyle(.secondary)
                                }
                                ForEach(task.threads, id: \.self) { thread in
                                    NavigationLink(value: TaskRoute.worker(id, thread)) {
                                        Label("Thread " + String(thread.rawValue.suffix(8)), systemImage: "bubble.left.and.bubble.right")
                                    }
                                    .accessibilityIdentifier("worker-" + thread.rawValue)
                                }
                            }
                        }
                        .navigationTitle("Task").navigationBarTitleDisplayMode(.inline)
                    }
                case .worker(let task, let thread):
                    if let board, let inventory, board.task(task)?.threads.contains(thread) == true {
                        WorkerConversation(client: client, host: host, board: board,
                                           task: task, thread: thread, name: name, icon: icon,
                                           standing: standing, inventory: inventory, answered: $answered)
                            .id(thread)
                    }
                }
            }
        }
        .task(id: attempt) { await follow() }
    }

    @MainActor private func follow() async {
        loading = true
        let view = await client.managementShell()
        inventory = view
        defer { view.close() }
        for await state in view.updates {
            let connection = await client.status
            guard !Task.isCancelled else { return }
            guard case .connected(let hello) = connection, host.accepts(hello), hello.role == .operator else {
                board = nil
                path = []
                loading = false
                return
            }
            board = TaskBoard(snapshot: state.value, sync: state.sync, role: hello.role,
                              bot: bot, standing: standing)
            loading = state.sync == .syncing
            path = Array(path.prefix { route in
                switch route {
                case .task(let id): return board?.task(id) != nil
                case .worker(let task, let thread): return board?.task(task)?.threads.contains(thread) == true
                }
            })
        }
        if !Task.isCancelled {
            board = nil
            path = []
            loading = false
        }
    }
}

private struct TaskLine: View {
    let task: Wire.TaskSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: task.title).font(.headline)
            if let doing = task.doing { Text(verbatim: doing).font(.subheadline) }
            if task.needsUser {
                Label("Needs your attention", systemImage: "person.crop.circle.badge.exclamationmark")
                    .font(.subheadline).foregroundStyle(.orange)
            }
            HStack {
                Text(verbatim: task.phase.rawValue.capitalized)
                if task.openDecisions > 0 {
                    Text("Pending decisions · \(task.openDecisions)")
                }
                Spacer()
                Text(Date(timeIntervalSince1970: Double(task.updatedAt) / 1000), style: .relative)
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}

private struct WorkerConversation: View {
    let client: Client
    let host: Host
    let board: TaskBoard
    let task: Wire.TaskId
    let thread: Wire.ThreadId
    let name: String
    let icon: String?
    let standing: Wire.ThreadId
    let inventory: LiveView<Wire.ShellSnapshot>
    @Binding var answered: Set<Wire.RequestId>
    @Environment(\.scenePhase) private var phase
    @State private var worker: LiveView<ThreadState>?
    @State private var outcome: String?
    @State private var sending = false
    @State private var transcript: ThreadState?
    @State private var loading = true

    var body: some View {
        Group {
            if let transcript {
                Conversation(transcript: transcript, name: name, icon: icon, live: true)
            } else if loading {
                ProgressView("Loading thread…")
            } else {
                ContentUnavailableView("Thread unavailable", systemImage: "bubble.left")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let transcript, phase == .active {
                VStack {
                    if let outcome { Text(verbatim: outcome).font(.callout) }
                    if let worker, !sending,
                       let approval = board.approval(transcript.stream, sync: .live, task: task, selected: thread),
                       !answered.contains(approval.decision.request) {
                        WorkerReview(approval: approval) { choice in
                            submit(approval, choice: choice, worker: worker)
                        }
                        .id(approval)
                    }
                }
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
            }
        }
        .navigationTitle("Worker thread")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: thread) { await follow() }
    }

    @MainActor private func submit(_ approval: WorkerApproval, choice: WorkerApproval.Choice,
                                   worker: LiveView<ThreadState>) {
        guard !sending, phase == .active, let transcript,
              board.approval(transcript.stream, sync: .live, task: task, selected: thread) == approval,
              answered.insert(approval.decision.request).inserted else { return }
        sending = true
        outcome = "Sending answer…"
        Task {
            let result = await client.answerWorker(approval, choice: choice,
                server: host.credentials.server, log: host.log, bot: board.bot, standing: standing,
                shell: inventory, worker: worker)
            sending = false
            outcome = result.rawValue
        }
    }

    @MainActor private func follow() async {
        let view = await client.thread(thread)
        worker = view
        defer { view.close() }
        for await state in view.updates {
            let connection = await client.status
            guard !Task.isCancelled else { return }
            guard case .connected(let hello) = connection, host.accepts(hello), hello.role == .operator else {
                transcript = nil
                loading = false
                return
            }
            loading = state.sync == .syncing
            transcript = board.accepts(state.value?.stream, sync: state.sync,
                                       task: task, selected: thread) ? state.value : nil
        }
        if !Task.isCancelled {
            transcript = nil
            loading = false
        }
    }
}

private struct WorkerReview: View {
    let approval: WorkerApproval
    let answer: (WorkerApproval.Choice) -> Void
    @State private var selection: WorkerApproval.Choice?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: approval.action.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                .font(.headline)
            ScrollView {
                Text(verbatim: String(decoding: approval.summary, as: UTF8.self))
                    .font(.body.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 130)
            if let selection {
                HStack {
                    Button("Cancel") { self.selection = nil }
                        .accessibilityIdentifier("approval-cancel")
                    Spacer()
                    Button(selection == .allow ? "Confirm allow once" : "Confirm denial") {
                        answer(selection)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("approval-confirm")
                }
            } else {
                HStack {
                    Button("Deny", role: .destructive) { selection = .deny }
                        .accessibilityIdentifier("approval-deny")
                    Spacer()
                    Button("Allow once") { selection = .allow }
                        .accessibilityIdentifier("approval-allow")
                }
            }
        }
        .buttonStyle(.bordered)
        .padding()
    }
}
