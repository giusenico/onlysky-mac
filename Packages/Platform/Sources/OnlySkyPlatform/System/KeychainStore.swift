import Foundation
import OnlySkyContract
import Security

/// A Keychain failure. Carries the operation and OSStatus only, never the secret.
public struct KeychainError: Error, Equatable, LocalizedError, Sendable {
    public let operation: String
    public let status: OSStatus

    public init(operation: String, status: OSStatus) {
        self.operation = operation
        self.status = status
    }

    public var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? tr("errore sconosciuto", "unknown error")
        return tr("Portachiavi: \(operation) non riuscito (OSStatus \(status): \(message))",
            "Keychain: \(operation) failed (OSStatus \(status): \(message))")
    }
}

/// `SecretStoring` on the login (file-based) Keychain: generic password, service `local.onlysky`,
/// account = secret name. Not the data-protection keychain: `onlysky doctor` checks the file-based one.
public struct KeychainStore: SecretStoring {
    public static let defaultService = "local.onlysky"

    public let service: String

    public init(service: String = KeychainStore.defaultService) {
        self.service = service
    }

    public func read(_ name: String) throws -> String? {
        var query = baseQuery(name)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
                throw KeychainError(operation: tr("lettura (dato non UTF-8)", "reading (data is not UTF-8)"), status: errSecDecode)
            }
            return value
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(operation: tr("lettura", "reading"), status: status)
        }
    }

    public func write(_ name: String, value: String) throws {
        let data = Data(value.utf8)
        let update = SecItemUpdate(baseQuery(name) as CFDictionary, [kSecValueData: data] as CFDictionary)
        switch update {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = baseQuery(name)
            item[kSecValueData] = data
            item[kSecAttrLabel] = "OnlySky (\(name))"
            let add = SecItemAdd(item as CFDictionary, nil)
            guard add == errSecSuccess else { throw KeychainError(operation: tr("scrittura", "writing"), status: add) }
        default:
            throw KeychainError(operation: tr("aggiornamento", "updating"), status: update)
        }
    }

    /// Whether the secret exists. Asks for attributes only, never the data, so it does not trigger
    /// the Keychain's access prompt (for `onlysky doctor`). Any error counts as "not present".
    public func contains(_ name: String) -> Bool {
        var query = baseQuery(name)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
    }

    /// Deleting a secret that does not exist is not an error.
    public func delete(_ name: String) throws {
        let status = SecItemDelete(baseQuery(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(operation: tr("eliminazione", "deleting"), status: status)
        }
    }

    /// No `kSecUseDataProtectionKeychain`: the item lives in the login keychain.
    private func baseQuery(_ name: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: name,
        ]
    }
}
