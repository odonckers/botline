import Foundation
import BotdClient

@main
struct TaskChecks {
    static func main() throws {
        let bot = Wire.BotId(rawValue: "chief")
        let other = Wire.BotId(rawValue: "scout")
        let standing = Wire.ThreadId(rawValue: "standing")
        let worker = Wire.ThreadId(rawValue: "worker")
        let first = Wire.TaskId(rawValue: "one")
        let second = Wire.TaskId(rawValue: "two")
        let owner = Wire.BotSummary(id: bot, name: "Chief", standingThread: standing)
        var job = Wire.TaskSummary(bot: bot, createdAt: 1, id: first, needsUser: true,
            openDecisions: 1, phase: .working, threads: [worker], title: "Build", updatedAt: 2)
        let later = Wire.TaskSummary(bot: bot, createdAt: 1, id: second, needsUser: false,
            openDecisions: 0, phase: .queued, threads: [], title: "Review", updatedAt: 3)
        let foreign = Wire.TaskSummary(bot: other, createdAt: 1, id: .init(rawValue: "three"),
            needsUser: true, openDecisions: 1, phase: .working, threads: [], title: "Private", updatedAt: 4)
        var shell = Wire.ShellSnapshot(decisions: [], projects: [], threads: [],
            bots: [owner], tasks: [later, foreign, job])
        func board(_ sync: Sync = .live, _ role: Wire.Role = .operator) -> TaskBoard? {
            TaskBoard(snapshot: shell, sync: sync, role: role, bot: bot, standing: standing)
        }
        precondition(board()?.tasks.map(\.id) == [first, second])
        precondition(board(.stale) == nil && board(.syncing) == nil && board(.failed) == nil)
        precondition(board(.live, .observer) == nil && board(.live, .agent) == nil)
        var thread = Wire.Thread(archived: false, createdAt: 1, id: worker, items: [],
            lastActivityAt: 2, model: .init(model: .init(rawValue: "test")),
            permissionMode: .approvalRequired, profile: .init(rawValue: "test"),
            project: .init(rawValue: "project"), requests: [], title: "Worker", turns: [],
            role: .worker(.init(bot: bot, parent: standing, task: first)))
        var streamID = worker
        func allowed(_ sync: Sync = .live) -> Bool {
            board()?.accepts(.init(id: streamID, version: 1, thread: thread), sync: sync, task: first, selected: worker) == true
        }
        precondition(allowed() && !allowed(.stale) && !allowed(.failed))
        streamID = standing
        precondition(!allowed())
        streamID = worker
        let valid = thread
        thread.role = .worker(.init(bot: other, parent: standing, task: first))
        precondition(!allowed())
        thread.role = .worker(.init(bot: bot, parent: standing, task: second))
        precondition(!allowed())
        thread.role = .session
        precondition(!allowed())
        thread = valid
        thread.id = standing
        precondition(!allowed())
        thread = valid
        let turn = Wire.TurnId(rawValue: "turn")
        let running = Wire.Turn(id: turn, interruptRequested: false, ordinal: 1,
            prompt: .init(rawValue: "item"), promptDropped: false, ran: true, state: .running)
        thread.turns = [running]
        let requestID = Wire.RequestId(rawValue: "request")
        let details = Wire.RequestDetails.Approval(action: .command, options: [
            .init(id: "allow", label: "Allow once"), .init(id: "deny", label: "Deny")
        ], summary: "Run swift test")
        let decision = Wire.Decision(details: .approval(details), project: thread.project,
            request: requestID, thread: worker, turn: turn, task: first)
        let request = Wire.Request(details: decision.details, id: requestID, turn: turn)
        func review(_ sync: Sync = .live) -> WorkerApproval? {
            board()?.approval(.init(id: worker, version: 1, thread: thread),
                              sync: sync, task: first, selected: worker)
        }
        shell.decisions = [decision]
        precondition(review() == nil)
        thread.requests = [request]
        guard let original = review() else { fatalError("No matching approval") }
        precondition(original.decision == decision && review(.stale) == nil)
        thread.turns = []
        precondition(review() == nil)
        thread.turns = [running, running]
        precondition(review() == nil)
        thread.turns = [running]
        thread.turns[0].state = .cancelled
        precondition(review() == nil)
        thread.turns = [running]
        thread.turns[0].interruptRequested = true
        precondition(review() == nil)
        thread.turns = [running]
        thread.archived = true
        precondition(review() == nil)
        thread.archived = false
        thread.requests = [request, request]
        precondition(review() == nil)
        thread.requests = [request]
        thread.requests[0].resolution = .withdrawn
        precondition(review() == nil)
        thread.requests = [request]
        shell.decisions = [decision, decision]
        precondition(review() == nil)
        for key in ["project", "turn", "task", "thread", "request"] {
            var changed = decision
            switch key {
            case "project": changed.project = .init(rawValue: "other")
            case "turn": changed.turn = .init(rawValue: "other")
            case "task": changed.task = second
            case "thread": changed.thread = standing
            default: changed.request = .init(rawValue: "other")
            }
            shell.decisions = [changed]
            precondition(review() == nil)
        }
        for key in ["description", "label", "reordered", "scope", "extra", "action", "blank"] {
            var unsupported = details
            switch key {
            case "description": unsupported.options[0].description = "For this session"
            case "label": unsupported.options[0].label = "Allow"
            case "reordered": unsupported.options.reverse()
            case "scope": unsupported.options[0].id = "always"
            case "extra": unsupported.options.append(.init(id: "other", label: "Other"))
            case "action": unsupported.action = .other
            default: unsupported.summary = " "
            }
            shell.decisions[0].request = requestID
            shell.decisions[0].details = .approval(unsupported)
            thread.requests[0].details = .approval(unsupported)
            precondition(review() == nil)
        }
        var edited = details
        edited.summary = "Run swift build"
        shell.decisions = [decision]
        thread.requests[0].details = .approval(edited)
        precondition(review() == nil)
        shell.decisions[0].details = .approval(edited)
        precondition(review() != nil && review() != original)
        shell.decisions = []
        thread = valid
        print("One-use approvals require matching live, unresolved decisions and worker requests.")
        shell.tasks = [later]
        precondition(!allowed() && board()?.task(first) == nil)
        shell.tasks = [job, job]
        precondition(board() == nil)
        job.threads = [worker, worker]
        shell.tasks = [job]
        precondition(board() == nil)
        job.threads = [standing]
        shell.tasks = [job]
        precondition(board() == nil)
        job.threads = [worker]
        job.needsUser = false
        shell.tasks = [job, later]
        precondition(board()?.tasks.map(\.id) == [second, first])
        shell.bots = [.init(id: bot, name: "Renamed", standingThread: standing)]
        precondition(allowed())
        shell.bots = [.init(id: other, name: "Chief", standingThread: standing)]
        precondition(board() == nil)
        shell.bots = [owner]
        shell.bots = [owner, .init(id: other, name: "Other", standingThread: worker)]
        precondition(board() == nil)
        shell.bots = [owner]
        shell.tasks = nil
        precondition(board() == nil)
        shell.tasks = []
        precondition(board()?.tasks.isEmpty == true)
        if CommandLine.arguments.count == 2 {
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            let frames = try JSONDecoder().decode([Wire.SnapshotBody].self, from: data)
            guard frames.count == 2, case .shell(let snapshot) = frames[0],
                  case .thread(let detail) = frames[1],
                  let chief = snapshot.bots?.first, let home = chief.standingThread,
                  let visible = TaskBoard(snapshot: snapshot, sync: .live, role: .operator,
                                          bot: chief.id, standing: home),
                  visible.tasks.count == 1, let task = visible.tasks.first,
                  let id = task.threads.first, let thread = detail.stream.thread,
                  let turn = thread.turns.first else { fatalError("Invalid task fixture") }
            let ids = [thread.project.rawValue, turn.id.rawValue] + thread.items.map { $0.id.rawValue }
            precondition(ids.allSatisfy { UUID(uuidString: $0) != nil })
            precondition(Set(ids).count == ids.count)
            precondition(thread.items.first?.id == turn.prompt)
            precondition(thread.items.allSatisfy { $0.turn == turn.id })
            precondition(visible.accepts(detail.stream, sync: .live, task: task.id, selected: id))
            guard let pending = visible.approval(detail.stream, sync: .live, task: task.id, selected: id) else {
                fatalError("Fixture lacks a matching one-use request")
            }
            precondition(pending.decision == snapshot.decisions.first)
            var progress = task
            progress.doing = "Checking the manifest"
            progress.updatedAt += 1
            let updated = applyShellChanges(snapshot, [.taskUpserted(.init(task: progress))])
            precondition(updated.tasks?.map(\.id) == snapshot.tasks?.map(\.id))
            let refreshed = TaskBoard(snapshot: updated, sync: .live, role: .operator,
                                      bot: chief.id, standing: home)
            precondition(refreshed?.tasks == [progress])
            precondition(refreshed?.accepts(detail.stream, sync: .live, task: task.id, selected: id) == true)
            print("Decoded the operator shell and retained the worker transcript across a task update.")
        }
        print("Task checks passed for ordering, authority, removal, identity and worker ownership.")
    }
}
