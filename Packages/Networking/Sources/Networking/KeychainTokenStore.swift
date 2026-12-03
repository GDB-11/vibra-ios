import Foundation
import Security

struct KeychainError: Error, Equatable {
    let status: OSStatus
}

/// Guarda los tokens en el llavero (VIBR2-1068).
struct KeychainTokenStore: TokenStore {
    private let service: String
    private let account = "session"

    init(service: String = "vibra.Vibra.session") {
        self.service = service
    }

    func load() throws -> SessionTokens? {
        var query = baseQuery
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw KeychainError(status: status) }

        // Un contenido ilegible equivale a no tener sesión.
        return try? JSONDecoder().decode(SessionTokens.self, from: data)
    }

    func save(_ tokens: SessionTokens) throws {
        let attributes: [CFString: Any] = [
            kSecValueData: try JSONEncoder().encode(tokens),
            // Se puede leer con el dispositivo bloqueado (reproducción en segundo plano)
            // y no pasa a otros dispositivos.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = baseQuery.merging(attributes) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func clear() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private var baseQuery: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
    }
}
