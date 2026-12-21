import Foundation

// Values in this catalogue are defaults, never inferred current settings.
struct BotField: Identifiable, Hashable {
    let id: String
    let label: String
    let fallback: String
    let options: [String]
    init(_ id: String, _ label: String, _ fallback: String, _ options: [String] = []) {
        self.id = id
        self.label = label
        self.fallback = fallback
        self.options = options
    }
    static let description = BotField("description", "Description", "No description")
    static let common: [BotField] = [
        description, .init("instructions", "Instructions", "Required"),
        .init("model", "Model", "Server default · profile/model"),
        .init("permission_mode", "Permission mode", "Server default", ["approval_required","auto_accept_edits","auto","full_access"]),
        .init("soul", "Personality file", "Bot’s own Markdown file · empty disables it")
    ]
    static let access: [BotField] = [
        .init("access.reports_to", "Reports to", "You"),
        .init("access.talk_to", "Can message", "Nobody"),
        .init("access.delegate_to", "Can delegate to", "Nobody"),
        .init("access.escalate", "May escalate", "Yes", ["true","false"]),
        .init("access.oversee", "Can oversee", "None", ["none","reports","team"]),
        .init("access.sessions", "Session control", "None", ["none","start","manage"]),
        .init("access.create_bots", "Create bots", "No", ["no","ask","yes"]),
        .init("access.configure", "May configure", "Nothing"),
        .init("access.soul", "Personality changes", "Ask", ["ask","tell","locked"]),
        .init("access.ask_before", "Ask before", "No extra approvals")
    ]
    static let steps = ["message_bot","hand_off_task","start_worker","start_session","read_session",
                        "message_session","stop_session","create_bot","configure"]
    var multiple: Bool { ["access.talk_to","access.delegate_to","access.configure","access.ask_before"].contains(id) }
    var hint: String {
        switch id {
        case "access.ask_before": return Self.steps.joined(separator: ", ")
        case "access.configure": return "Bot names or self, settings, manager, reports, team, peers, all"
        case "access.talk_to", "access.delegate_to": return "Bot names or manager, reports, team, peers, all"
        case "model": return "Use a profile/model available on this server."
        case "soul": return "Relative path inside the server’s configuration folder."
        default: return "Default · " + fallback
        }
    }

    func encoded(_ value: String) -> String? {
        guard !value.contains("\0"), value.unicodeScalars.count <= 8000 else { return nil }
        if !options.isEmpty { return options.contains(value) ? value : nil }
        if id == "instructions", value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        if id == "model", value.range(of: #"\A[^/\s]+/\S+\z"#, options: .regularExpression) == nil { return nil }
        if id == "soul", value.hasPrefix("/") || value.split(separator: "/").contains("..") { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let data: Data?
        if multiple || id == "access.reports_to" {
            let names = value.isEmpty ? [] : value.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard Set(names).count == names.count, names.allSatisfy({
                id == "access.ask_before" ? Self.steps.contains($0) :
                    $0.range(of: #"\A[a-z0-9-]{1,64}\z"#, options: .regularExpression) != nil
            }) else { return nil }
            guard multiple || names.count <= 1 else { return nil }
            data = multiple ? try? encoder.encode(names) : try? encoder.encode(names.first ?? "")
        } else {
            data = try? encoder.encode(value)
        }
        guard let data else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return text.unicodeScalars.count <= 8000 ? text : nil
    }
}
