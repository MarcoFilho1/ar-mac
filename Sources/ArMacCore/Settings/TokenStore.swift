import Foundation
import Security

public protocol KeychainBackend {
    /// `nil`: o item não existe. Lança quando o Keychain recusa ou a pessoa cancela o aviso
    /// (`errSecUserCanceled`, `errSecAuthFailed`, `errSecInteractionNotAllowed`…).
    func read(service: String) throws -> String?
    func write(service: String, value: String) throws
}

public struct KeychainError: Error, Equatable { public let status: Int32 }

public struct SystemKeychain: KeychainBackend {
    public init() {}

    private func query(_ service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: NSUserName()]
    }

    public func read(service: String) throws -> String? {
        var q = query(service)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func write(service: String, value: String) throws {
        let data = Data(value.utf8)
        let update = SecItemUpdate(query(service) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainError(status: update) }
        var add = query(service)
        add[kSecValueData as String] = data
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}

public struct TokenStore {
    public static let service = "dev.marcofilho.armac.token"
    public static let legacyService = "lg-thinq-pat"

    private let backend: KeychainBackend

    public init(backend: KeychainBackend = SystemKeychain()) { self.backend = backend }

    private func clean(_ value: String?) -> String? {
        guard let t = value?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// Lê o item próprio; se faltar, migra uma vez o item antigo.
    /// Keychain recusado conta como sem token: a janela pede o token de novo.
    public func token() -> String? {
        if let own = clean(try? backend.read(service: Self.service)) { return own }
        guard let legacy = clean(try? backend.read(service: Self.legacyService)) else { return nil }
        try? backend.write(service: Self.service, value: legacy)
        return legacy
    }

    public func save(_ token: String) throws {
        guard let t = clean(token) else { return }
        try backend.write(service: Self.service, value: t)
    }
}
