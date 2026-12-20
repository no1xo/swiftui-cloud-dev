import Foundation
import Security

enum CredentialStoreError: Error, Equatable {
    case emptyCredential
    case itemNotFound
    case keychainFailure(OSStatus)
}

protocol CredentialStoring {
    @discardableResult
    func save(_ credential: String, reference: String) throws -> String
    func read(reference: String) throws -> String
    func delete(reference: String) throws
}

/// Stores provider secrets in the device-only Keychain.
/// Callers persist only the returned opaque reference, never the secret.
final class KeychainCredentialStore: CredentialStoring {
    private let service: String

    init(service: String = Bundle.main.bundleIdentifier ?? "com.no1xo.SwiftUICloudDev") {
        self.service = service
    }

    @discardableResult
    func save(_ credential: String, reference: String = UUID().uuidString) throws -> String {
        guard !credential.isEmpty else {
            throw CredentialStoreError.emptyCredential
        }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference as CFString,
            kSecAttrSynchronizable as String: false
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(credential.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return reference
        }
        guard updateStatus == errSecItemNotFound else {
            throw CredentialStoreError.keychainFailure(updateStatus)
        }

        var addQuery = baseQuery
        attributes.forEach { addQuery[$0.key] = $0.value }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw CredentialStoreError.keychainFailure(addStatus)
        }
        return reference
    }

    func read(reference: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference,
            kSecAttrSynchronizable as String: false,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            throw CredentialStoreError.itemNotFound
        }
        guard status == errSecSuccess else {
            throw CredentialStoreError.keychainFailure(status)
        }
        guard let data = result as? Data,
              let credential = String(data: data, encoding: .utf8) else {
            throw CredentialStoreError.keychainFailure(errSecDecode)
        }
        return credential
    }

    func delete(reference: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: reference,
            kSecAttrSynchronizable as String: false
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialStoreError.keychainFailure(status)
        }
    }
}
