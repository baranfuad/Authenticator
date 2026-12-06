import Foundation
import Security

enum KeychainError: Error, LocalizedError {
    case duplicateItem
    case itemNotFound
    case unexpectedStatus(OSStatus)
    case encodingFailed
    case decodingFailed
    case blockedInTests

    var errorDescription: String? {
        switch self {
        case .duplicateItem:
            return "This key already exists"
        case .itemNotFound:
            return "Key not found"
        case .unexpectedStatus(let status):
            return "Unexpected error: \(status)"
        case .encodingFailed:
            return "Failed to encode data"
        case .blockedInTests:
            return "The live Keychain service is not accessible from tests"
        case .decodingFailed:
            return "Failed to decode data"
        }
    }
}

final class KeychainService: Sendable {
    /// In a test process the shared instance uses a separate service so tests never touch real items.
    static let shared = KeychainService(
        service: NSClassFromString("XCTestCase") != nil ? "com.baranfuad.authenticator.tests" : "com.baranfuad.authenticator"
    )

    let service: String

    init(service: String) {
        self.service = service
    }

    private static let liveService = "com.baranfuad.authenticator"
    private static let isTestProcess = NSClassFromString("XCTestCase") != nil

    /// Second, independent safety net: even if a test is ever wired to the live service by mistake,
    /// every read and write to it is refused inside a test process.
    private func guardLiveService() throws {
        if Self.isTestProcess && service == Self.liveService {
            throw KeychainError.blockedInTests
        }
    }

    func save(data: Data, forKey key: String) throws {
        try guardLiveService()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let status = SecItemAdd(query as CFDictionary, nil)

        if status == errSecDuplicateItem {
            try update(data: data, forKey: key)
        } else if status != errSecSuccess {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func update(data: Data, forKey key: String) throws {
        try guardLiveService()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)

        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func load(forKey key: String) throws -> Data {
        try guardLiveService()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess else {
            if status == errSecItemNotFound {
                throw KeychainError.itemNotFound
            }
            throw KeychainError.unexpectedStatus(status)
        }

        guard let data = result as? Data else {
            throw KeychainError.decodingFailed
        }

        return data
    }

    func delete(forKey key: String) throws {
        try guardLiveService()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let status = SecItemDelete(query as CFDictionary)

        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func saveString(_ string: String, forKey key: String) throws {
        guard let data = string.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        try save(data: data, forKey: key)
    }

    func loadString(forKey key: String) throws -> String {
        let data = try load(forKey: key)
        guard let string = String(data: data, encoding: .utf8) else {
            throw KeychainError.decodingFailed
        }
        return string
    }
}