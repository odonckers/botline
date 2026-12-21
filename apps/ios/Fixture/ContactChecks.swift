import Foundation
import BotdClient

let bot = Wire.BotSummary(id: .init(rawValue: "0190a000-0000-7000-8000-000000000001"), name: "chief")
let shell = Wire.ShellSnapshot(decisions: [], projects: [], threads: [], bots: [bot])
let pin = String(repeating: "a", count: 64)
func inventory(_ fingerprint: String, _ name: String, _ sync: Sync = .live) -> [Contact] {
    listContacts(fingerprint: fingerprint, server: name, shell: shell, sync: sync, role: .observer)
}
let nas = inventory(pin, "nas")
let saved = nas[0].key!
let data = try JSONEncoder().encode(saved)
let fields = try JSONDecoder().decode([String: String].self, from: data)
precondition(fields == ["fingerprint": pin, "bot": bot.id.rawValue])
precondition(nas[0].directoryPolicy == "unknown")
precondition(resolveContact(saved, in: inventory(pin, "renamed"))?.key == saved)
precondition(resolveContact(saved, in: inventory(String(repeating: "b", count: 64), "nas")) == nil)
precondition(resolveContact(saved, in: inventory(pin, "nas", .stale)) == nil)
let renamedBot = Wire.BotSummary(id: bot.id, name: "captain")
let renamedShell = Wire.ShellSnapshot(decisions: [], projects: [], threads: [], bots: [renamedBot])
let renamed = listContacts(fingerprint: pin, server: "nas", shell: renamedShell, sync: .live, role: .operator)
precondition(resolveContact(saved, in: renamed)?.address == "captain@nas")
let replacement = Wire.BotSummary(id: .init(rawValue: "0190a000-0000-7000-8000-000000000099"), name: "chief")
let changed = Wire.ShellSnapshot(decisions: [], projects: [], threads: [], bots: [replacement])
precondition(resolveContact(saved, in: listContacts(fingerprint: pin, server: "nas", shell: changed, sync: .live, role: .operator)) == nil)
let local = sessionContacts(server: "nas", shell: shell, sync: .live, role: .operator)
precondition(local[0].key == nil && resolveContact(saved, in: local) == nil)
print("SDK contact checks passed. Key contains fingerprint and bot only. Renamed Chief and host, replaced UUID, changed pin, stale shell, ephemeral session and unknown policy verified.")
