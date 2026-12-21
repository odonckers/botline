import Foundation
import Security
import BotdClient

enum Host {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "sh.botd.mac",
        kSecAttrAccount as String: "preferred-server"
    ]

    private static let savedQuery = query.merging([kSecAttrAccount as String: "saved-contacts.v2"]) { _, new in new }

    static func loadContacts() throws -> Data? { try read(savedQuery) }
    static func saveContacts(_ data: Data) throws { try write(data, to: savedQuery) }

    static func load() throws -> Credentials? {
        guard let data = try read(query) else { return nil }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    private static func read(_ query: [String: Any]) throws -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(request as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let data = result as? Data else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(code))
        }
        return data
    }

    static func save(_ credentials: Credentials) throws {
        try write(JSONEncoder().encode(credentials), to: query)
    }

    private static func write(_ data: Data, to query: [String: Any]) throws {
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var code = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if code == errSecItemNotFound {
            code = SecItemAdd(query.merging(values) { _, value in value } as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
    }
}
