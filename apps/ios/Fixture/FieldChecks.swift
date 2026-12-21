import Foundation

@main struct FieldChecks {
    static func main() throws {
        let fields = BotField.common + BotField.access
        precondition(Set(fields.map(\.id)).count == 15)
        let input = [
            "description": "A \"test\"\nvalue", "instructions": "Respond", "model": "profile/model",
            "soul": "bots/chief.soul.md", "access.reports_to": "chief", "access.talk_to": "it,team",
            "access.delegate_to": "manager", "access.configure": "settings,self",
            "access.ask_before": BotField.steps.joined(separator: ",")
        ]
        for field in fields {
            precondition(field.encoded("a\0b") == nil)
            precondition(field.encoded(String(repeating: "a", count: 8001)) == nil)
            if let value = input[field.id] {
                precondition(field.encoded(value) != nil)
                if field.multiple {
                    precondition(field.encoded("") == "[]")
                    precondition(field.encoded("it,it") == nil)
                }
            } else {
                precondition(!field.options.isEmpty && field.encoded("unsupported") == nil)
                for option in field.options { precondition(field.encoded(option) == option) }
            }
        }
        for (id, invalid) in ["instructions": "  ", "model": "name", "soul": "a/../b",
                              "access.reports_to": "a,b", "access.ask_before": "unsupported",
                              "access.talk_to": "user@nas", "access.configure": "it,"] {
            precondition(fields.first { $0.id == id }!.encoded(invalid) == nil)
        }
        // Read the upstream test artifact only. The app does not decode contact frames.
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let fixture = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        let keys = Set(fixture["fields"] as! [String])
        let unavailable: Set<String> = ["id", "contact", "avatar", "avatar_still", "internal_senders", "model_options"]
        precondition(keys.count == 21 && keys == Set(fields.map(\.id)).union(unavailable))
        let visible = fixture["visible"] as! [String: Any]
        let response = visible["response"] as! [String: Any]
        let entries = response["entries"] as! [[String: Any]]
        precondition(entries.first?["avatar"] as? String == "orbit")
        precondition(entries.first?["avatar_still"] == nil)
        print("21 keys accounted for against bot-editor-v1.json. 15 preview field validators passed. Avatar fixture contains orbit and no poster path.")
    }
}
