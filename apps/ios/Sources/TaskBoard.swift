import BotdClient

/// A live view scoped to the contact whose conversation opened the sheet.
/// Keep IDs in the navigation path so removal also clears open details.
struct TaskBoard {
    let bot: Wire.BotId
    let tasks: [Wire.TaskSummary]

    init?(snapshot: Wire.ShellSnapshot?, sync: Sync, role: Wire.Role?,
          bot: Wire.BotId, standing: Wire.ThreadId) {
        guard sync == .live, role == .operator, let snapshot,
              let bots = snapshot.bots, let all = snapshot.tasks else { return nil }
        let owners = bots.filter { $0.id == bot }
        guard owners.count == 1, owners.first?.standingThread == standing else { return nil }

        var ids = Set<Wire.TaskId>()
        var threads = Set<Wire.ThreadId>()
        for task in all {
            guard ids.insert(task.id).inserted else { return nil }
            for thread in task.threads {
                guard thread != standing, threads.insert(thread).inserted else { return nil }
            }
        }
        self.bot = bot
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
}
