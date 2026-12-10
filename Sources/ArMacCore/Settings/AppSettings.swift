import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var tariff: Decimal? = Decimal(string: "0.95")
    public var showTempInMenuBar = true
    public var launchAtLogin = false
    public var clientID: String

    public init(tariff: Decimal? = Decimal(string: "0.95"), showTempInMenuBar: Bool = true, launchAtLogin: Bool = false, clientID: String = UUID().uuidString) {
        self.tariff = tariff
        self.showTempInMenuBar = showTempInMenuBar
        self.launchAtLogin = launchAtLogin
        self.clientID = clientID
    }

    enum CodingKeys: String, CodingKey { case tariff, showTempInMenuBar, launchAtLogin, clientID }

    // A tarifa vai como texto para não perder precisão no JSON.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tariff = try c.decodeIfPresent(String.self, forKey: .tariff).flatMap { Decimal(string: $0) }
        showTempInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showTempInMenuBar) ?? true
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        clientID = try c.decode(String.self, forKey: .clientID)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(tariff.map { "\($0)" }, forKey: .tariff)
        try c.encode(showTempInMenuBar, forKey: .showTempInMenuBar)
        try c.encode(launchAtLogin, forKey: .launchAtLogin)
        try c.encode(clientID, forKey: .clientID)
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
}
