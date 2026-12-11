import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var tariff: Decimal? = Decimal(string: "0.95")
    public var launchAtLogin = false
    public var clientID: String
    /// IP da TV na rede local (achado no pareamento).
    public var tvHost: String?
    /// MACs da TV (Wi-Fi e cabo) para ligá-la por Wake-on-LAN.
    public var tvMACs: [String] = []

    public init(tariff: Decimal? = Decimal(string: "0.95"), launchAtLogin: Bool = false, clientID: String = UUID().uuidString,
                tvHost: String? = nil, tvMACs: [String] = []) {
        self.tariff = tariff
        self.launchAtLogin = launchAtLogin
        self.clientID = clientID
        self.tvHost = tvHost
        self.tvMACs = tvMACs
    }

    enum CodingKeys: String, CodingKey { case tariff, launchAtLogin, clientID, tvHost, tvMACs }

    // A tarifa vai como texto para não perder precisão no JSON.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tariff = try c.decodeIfPresent(String.self, forKey: .tariff).flatMap { Decimal(string: $0) }
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        clientID = try c.decode(String.self, forKey: .clientID)
        // Campos da TV: ausentes (ajustes antigos) ou com tipo errado viram o padrão.
        tvHost = (try? c.decodeIfPresent(String.self, forKey: .tvHost)) ?? nil
        tvMACs = (try? c.decodeIfPresent([String].self, forKey: .tvMACs)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(tariff.map { "\($0)" }, forKey: .tariff)
        try c.encode(launchAtLogin, forKey: .launchAtLogin)
        try c.encode(clientID, forKey: .clientID)
        try c.encodeIfPresent(tvHost, forKey: .tvHost)
        try c.encode(tvMACs, forKey: .tvMACs)
    }

    /// Aceita "0,95", "0.95" e "R$ 1,02". Rejeita vazio, texto e valores ≤ 0.
    public static func parseTariff(_ text: String) -> Decimal? {
        var s = text.replacingOccurrences(of: "R$", with: "").filter { !$0.isWhitespace }
        s = s.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty, s.allSatisfy({ $0.isNumber || $0 == "." }),
              let value = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")), value > 0 else { return nil }
        return value
    }
}

public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "settings"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Lê os ajustes; na primeira vez cria o `clientID` e grava.
    public func load() -> AppSettings {
        if let data = defaults.data(forKey: key), let s = try? JSONDecoder().decode(AppSettings.self, from: data) { return s }
        let fresh = AppSettings()
        save(fresh)
        return fresh
    }

    public func save(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: key) }
    }

    /// Lê, muda e grava. O ar e a TV usam isto para um não apagar o que o outro gravou.
    @discardableResult
    public func update(_ change: (inout AppSettings) -> Void) -> AppSettings {
        var s = load()
        change(&s)
        save(s)
        return s
    }
}
