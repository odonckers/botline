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
                    if let board, board.task(task)?.threads.contains(thread) == true {
                        WorkerConversation(client: client, host: host, board: board,
                                           task: task, thread: thread, name: name, icon: icon)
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
        .navigationTitle("Worker thread")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: thread) { await follow() }
    }

    @MainActor private func follow() async {
        let view = await client.thread(thread)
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
