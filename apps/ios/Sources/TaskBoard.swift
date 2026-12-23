import BotdClient
import Foundation

/// A live view scoped to the contact whose conversation opened the sheet.
/// Keep IDs in the navigation path so removal also clears open details.
struct TaskBoard {
    let bot: Wire.BotId
    let tasks: [Wire.TaskSummary]
    private let decisions: [Wire.Decision]

    init?(snapshot: Wire.ShellSnapshot?, sync: Sync, role: Wire.Role?,
          bot: Wire.BotId, standing: Wire.ThreadId) {
        guard sync == .live, role == .operator, let snapshot,
              let bots = snapshot.bots, let all = snapshot.tasks else { return nil }
        let owners = bots.filter { $0.id == bot }
        guard owners.count == 1, owners.first?.standingThread == standing else { return nil }

        var ids = Set<Wire.TaskId>()
        let homes = bots.compactMap(\.standingThread)
        var threads = Set(homes)
        guard threads.count == homes.count else { return nil }
        for task in all {
            guard ids.insert(task.id).inserted else { return nil }
            for thread in task.threads {
                guard !thread.rawValue.isEmpty, threads.insert(thread).inserted else { return nil }
            }
        }
        self.bot = bot
        decisions = snapshot.decisions
        tasks = all.filter { $0.bot == bot }.sorted {
            if $0.needsUser != $1.needsUser { return $0.needsUser }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.rawValue < $1.id.rawValue
        }
    }

    func task(_ id: Wire.TaskId) -> Wire.TaskSummary? {
        tasks.first { $0.id == id }
    }

    func accepts(_ stream: Wire.ThreadStream?, sync: Sync, task id: Wire.TaskId,
                 selected: Wire.ThreadId) -> Bool {
        guard sync == .live, task(id)?.threads.contains(selected) == true,
              let stream, stream.id == selected, let thread = stream.thread,
              thread.id == selected, case .worker(let owner) = thread.role else { return false }
        return owner.bot == bot && owner.task == id
    }

    /// Both subscriptions must independently describe the same open request.
    func approval(_ stream: Wire.ThreadStream?, sync: Sync, task: Wire.TaskId,
                  selected: Wire.ThreadId) -> WorkerApproval? {
        guard accepts(stream, sync: sync, task: task, selected: selected),
              let thread = stream?.thread, !thread.archived else { return nil }
        let pending = decisions.filter { $0.thread == selected }
        guard pending.count == 1, let decision = pending.first,
              decision.project == thread.project, decision.task == task,
              !decision.project.rawValue.isEmpty, !decision.turn.rawValue.isEmpty,
              !decision.request.rawValue.isEmpty,
              decisions.filter({ $0.request == decision.request }).count == 1,
              case .approval(let details) = decision.details,
              [.command, .fileChange, .fileRead, .tool].contains(details.action),
              !details.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              details.options == [.init(id: "allow", label: "Allow once"), .init(id: "deny", label: "Deny")]
        else { return nil }
        let turns = thread.turns.filter { $0.id == decision.turn }
        guard turns.count == 1, let turn = turns.first, turn.state == .running,
              !turn.interruptRequested, !turn.promptDropped else { return nil }
        let requests = thread.requests.filter { $0.id == decision.request }
        guard requests.count == 1, let request = requests.first, request.resolution == nil,
              request.turn == decision.turn, request.details == decision.details,
              case .approval(let copy) = request.details,
              copy.summary.utf8.elementsEqual(details.summary.utf8) else { return nil }
        return WorkerApproval(decision: decision, summary: Data(details.summary.utf8), action: details.action)
    }
}

struct WorkerApproval: Hashable, Sendable {
    let decision: Wire.Decision
    // Swift considers canonically equivalent strings equal. Bind the confirmation
    // to the original bytes too, since a command may contain literal paths.
    let summary: Data
    let action: Wire.ApprovalAction

    enum Choice: String, Sendable { case allow, deny }
    enum Result: String, Sendable {
        case accepted = "Answer accepted."
        case changed = "Request changed. Review it again in botui."
        case rejected = "Answer rejected. Check the request in botui."
        case unknown = "Answer unconfirmed. Check botui before trying again."
    }
}

extension Client {
    /// Re-read both subscriptions on the same actor that enqueues the request.
    /// Never use the retrying command API for an interactive approval.
    func answerWorker(_ approval: WorkerApproval, choice: WorkerApproval.Choice,
                      server: String, log: Wire.LogId, bot: Wire.BotId, standing: Wire.ThreadId,
                      shell: LiveView<Wire.ShellSnapshot>, worker: LiveView<ThreadState>) async -> WorkerApproval.Result {
        let inventory = shell.state
        let transcript = worker.state
        let decision = approval.decision
        guard !Task.isCancelled, !shell.isClosed, !worker.isClosed,
              case .connected(let hello) = status, hello.role == .operator,
              hello.logID == log, hello.server == server, let task = decision.task,
              let board = TaskBoard(snapshot: inventory.value, sync: inventory.sync,
                                    role: hello.role, bot: bot, standing: standing),
              board.approval(transcript.value?.stream, sync: transcript.sync, task: task,
                             selected: decision.thread) == approval else { return .changed }
        let command = Wire.ThreadCommand.answerRequest(.init(
            answer: .choose(.init(option: choice.rawValue)), request: decision.request))
        do {
            let response = try await request(.threadCommand(.init(
                command: command, commandID: commandID(), thread: decision.thread)))
            switch response {
            case .outcome(.accepted): return .accepted
            case .outcome(.rejected): return .rejected
            default: return .unknown
            }
        } catch {
            return .unknown
        }
    }
}
