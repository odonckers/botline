import BotdClient
import SwiftUI
import Security

struct SavedBot: Codable, Identifiable {
    let key: ContactKey
    var address: String?
    var localIcon: String?
    var alias: String
    var id: Wire.BotId { key.bot }
}

extension DirectoryContact {
    var botName: String { String(address.prefix { $0 != "@" }) }
}

struct Host: Codable, Identifiable {
    var credentials: Credentials
    let log: Wire.LogId
    var alias: String
    var contacts: [SavedBot] = []
    var id: String { credentials.fingerprint + "/" + log.rawValue }

    func candidates(in rows: [DirectoryContact]) -> [DirectoryContact] {
        rows.filter { row in
            row.key?.fingerprint == credentials.fingerprint && !contacts.contains { $0.key == row.key && $0.address == row.address }
        }
    }

    // Old Keychain records nested the UUID under the paired host. Upgrade on the next save.
    static func restore(_ data: Data) throws -> Host {
        let decoder = JSONDecoder()
        if let host = try? decoder.decode(Host.self, from: data) { return host }
        struct Legacy: Decodable {
            struct Entry: Decodable { let id: Wire.BotId; let alias: String }
            let credentials: Credentials
            let log: Wire.LogId
            let alias: String
            let contacts: [Entry]
        }
        let old = try decoder.decode(Legacy.self, from: data)
        let contacts = try old.contacts.map { entry in
            let fields = ["fingerprint": old.credentials.fingerprint, "bot": entry.id.rawValue]
            let key = try decoder.decode(ContactKey.self, from: JSONEncoder().encode(fields))
            return SavedBot(key: key, alias: entry.alias)
        }
        return Host(credentials: old.credentials, log: old.log, alias: old.alias, contacts: contacts)
    }

    func accepts(_ hello: Wire.ServerHello?) -> Bool {
        hello?.logID == log && hello?.server == credentials.server
    }
}

@MainActor @Observable final class Directory {
    var route = ConnectionRoute.system
    private(set) var hosts: [Host] = []
    var problem: Issue?
    private var service = "dev.odonckers.botd.hosts.v1"
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
    }

    init() { reload() }

    func reload() {
        problem = nil
        do {
            #if DEBUG && targetEnvironment(simulator)
            let env = ProcessInfo.processInfo.environment
            if env["BOTD_FIXTURE"] != nil {
                service = "dev.odonckers.botd.hosts.v1.fixture"
                if env["BOTD_SEED"] == "empty" { SecItemDelete(query as CFDictionary) }
                if env["BOTD_SEED"] == "1" {
                    SecItemDelete(query as CFDictionary)
                    let credentials = Credentials(host: "127.0.0.1", port: 46174,
                        fingerprint: String(repeating: "0", count: 64),
                        token: .init(rawValue: "bdt_" + String(repeating: "a", count: 64)),
                        device: .init(rawValue: "test"), server: "fixture", role: .observer)
                    let legacy: [String: Any] = [
                        "credentials": try JSONSerialization.jsonObject(with: JSONEncoder().encode(credentials)),
                        "log": "offline", "alias": "MacBook",
                        "contacts": [["id": "0190a000-0000-7000-8000-000000000001", "alias": "chief"]]
                    ]
                    try save(Host.restore(JSONSerialization.data(withJSONObject: legacy)))
                }
            }
            #endif
            var request = query
            request[kSecMatchLimit as String] = kSecMatchLimitAll
            request[kSecReturnData as String] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(request as CFDictionary, &result)
            if status == errSecItemNotFound { return }
            guard status == errSecSuccess else { throw Issue.keychain(status) }
            guard let data = result as? [Data] else { throw Issue.storage }
            hosts = try data.map(Host.restore).sorted { $0.alias < $1.alias }
        } catch { problem = .describe(error) }
    }

    func save(_ host: Host, remove: Bool = false) throws {
        var key = query
        key[kSecAttrAccount as String] = host.id
        if remove {
            let status = SecItemDelete(key as CFDictionary)
            guard status == errSecSuccess else { throw Issue.keychain(status) }
            hosts.removeAll { $0.id == host.id }
            return
        }
        guard !hosts.contains(where: { $0.id != host.id && $0.alias.lowercased() == host.alias.lowercased() })
        else { throw Issue.duplicate }
        let value = [kSecValueData as String: try JSONEncoder().encode(host)]
        var record = key
        record[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        record[kSecValueData as String] = value[kSecValueData as String]
        let status = SecItemAdd(record as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update = SecItemUpdate(key as CFDictionary, value as CFDictionary)
            guard update == errSecSuccess else { throw Issue.keychain(update) }
        } else if status != errSecSuccess { throw Issue.keychain(status) }
        hosts.removeAll { $0.id == host.id }
        hosts.append(host)
        hosts.sort { $0.alias < $1.alias }
    }

    func add(_ bot: DirectoryContact, to host: Host) throws {
        guard var current = hosts.first(where: { $0.id == host.id }),
              current.credentials == host.credentials else { throw Issue.identity }
        guard let key = bot.key, key.fingerprint == host.credentials.fingerprint,
              !current.contacts.contains(where: { $0.address == bot.address && $0.key != key }) else { throw Issue.identity }
        if let index = current.contacts.firstIndex(where: { $0.key == key }) {
            current.contacts[index].address = bot.address
        } else {
            current.contacts.append(SavedBot(key: key, address: bot.address, alias: bot.botName))
        }
        try save(current)
    }

    func setIcon(_ icon: String, for key: ContactKey, on host: Host) throws {
        guard var current = hosts.first(where: { $0.id == host.id }),
              current.credentials == host.credentials,
              let index = current.contacts.firstIndex(where: { $0.key == key }) else { throw Issue.identity }
        current.contacts[index].localIcon = icon
        try save(current)
    }

    func pair(_ uri: PairingURI, alias: String, replacing old: Host?) async throws -> String {
        guard let pin = uri.fingerprint else { throw Issue.missing }
        if let old, old.credentials.fingerprint != pin { throw Issue.identity }
        guard !hosts.contains(where: { $0.id != old?.id && $0.alias.lowercased() == alias.lowercased() })
        else { throw Issue.duplicate }
        if old == nil && hosts.contains(where: { $0.credentials.fingerprint == pin }) { throw Issue.existing }
        let credentials = try await route.pair(uri)
        let client = try await route.connect(credentials)
        let hello = await client.hello
        await client.close()
        guard let hello, hello.server == credentials.server else { throw Issue.identity }
        var host = Host(credentials: credentials, log: hello.logID, alias: alias)
        if let old {
            guard old.id == host.id, old.accepts(hello) else { throw Issue.identity }
            host.contacts = old.contacts
        } else if hosts.contains(where: { $0.id == host.id }) { throw Issue.duplicate }
        try save(host)
        return host.id
    }
}
