import Foundation
import BotdClient

/// An SDK reference and last confirmed address. Never a cached authorization.
struct SavedContact: Codable, Equatable {
    let key: ContactKey
    let address: String?
    let log: Wire.LogId?

    var friendlyName: String {
        let name = (address ?? "").prefix { $0 != "@" }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    func belongs(to host: HostBinding?) -> Bool {
        guard let host, host.certificate == key.fingerprint else { return false }
        return log == host.log || (log == nil && address == nil)
    }

    func matches(_ row: DirectoryContact, on host: HostBinding?) -> Bool {
        belongs(to: host) && row.key == key && (address == nil || address == row.address)
    }
}

extension Session {
    func isSaved(_ row: DirectoryContact) -> Bool {
        saved.contains { $0.matches(row, on: binding) }
    }

    private func store(_ entries: [SavedContact]) {
        do {
            try writeSaved(JSONEncoder().encode(entries))
            saved = entries
        } catch {
            storageProblem = Problem("Contact not saved", "Reload your saved contacts and try again.", "contact_write", cause: error)
        }
    }

    func remove(_ item: SavedContact) {
        guard item.belongs(to: binding), !savingContact, storageProblem == nil else { return }
        store(saved.filter { $0 != item })
    }

    func toggle(_ row: DirectoryContact) async {
        guard !savingContact, storageProblem == nil, let client, let host = binding,
              let key = row.key, key.fingerprint == host.certificate, contacts.contains(row) else { return }
        if let existing = saved.first(where: { $0.matches(row, on: host) }) {
            remove(existing)
            return
        }
        savingContact = true
        defer { savingContact = false }
        do {
            let result = try await client.contactDirectory(address: row.address)
            guard self.client === client, binding == host, contacts.contains(row) else { return }
            guard result == .available([row]),
                  !saved.contains(where: {
                    ($0.key == key && !$0.belongs(to: host)) ||
                    ($0.belongs(to: host) && $0.address == row.address && $0.key != key)
                  }) else {
                lookupProblem = Problem("Bot identity changed", "Verify the address before replacing a saved contact.", "contact_identity")
                return
            }
            store(saved.filter { $0.key != key } + [SavedContact(key: key, address: row.address, log: host.log)])
        } catch {
            guard self.client === client else { return }
            lookupProblem = Problem("Couldn’t verify this bot", "Refresh contacts before saving again.", "contact_verify", cause: error)
        }
    }
}
