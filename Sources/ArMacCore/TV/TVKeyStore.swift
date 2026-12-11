import Foundation

/// Chave de pareamento da TV no Keychain, com migração única do item antigo.
public struct TVKeyStore {
    public static let service = "dev.marcofilho.armac.tv-key"
    public static let legacyService = "armac-tv-client-key"

    private let backend: KeychainBackend

    public init(backend: KeychainBackend = SystemKeychain()) { self.backend = backend }

    private func clean(_ value: String?) -> String? {
        guard let t = value?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// Lê o item próprio; se ele não existe, migra uma vez o item antigo.
    /// Item próprio vazio (depois de `clear`) não volta a migrar.
    /// `nil` = sem chave; lança se o Keychain recusou a leitura (não é o mesmo que não ter chave).
    public func load() throws -> String? {
        if let own = try backend.read(service: Self.service) { return clean(own) }
        guard let legacy = clean(try backend.read(service: Self.legacyService)) else { return nil }
        try? backend.write(service: Self.service, value: legacy)
        return legacy
    }

    public func save(_ key: String) throws {
        guard let k = clean(key) else { return }
        try backend.write(service: Self.service, value: k)
    }

    /// Esquece a chave. Grava o item próprio vazio em vez de apagar por dois motivos:
    /// o `KeychainBackend` não tem operação de apagar, e o item vazio marca que a migração
    /// já aconteceu. Sem ele, `load()` copiaria de novo a chave antiga (`armac-tv-client-key`),
    /// e "esquecer a TV" traria de volta uma chave que a TV talvez já recuse.
    public func clear() throws {
        try backend.write(service: Self.service, value: "")
    }
}
