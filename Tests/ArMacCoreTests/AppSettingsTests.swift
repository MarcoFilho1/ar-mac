import Foundation
import Testing
@testable import ArMacCore

@Test func parsesTariff() {
    #expect(AppSettings.parseTariff("0,95") == Decimal(string: "0.95"))
    #expect(AppSettings.parseTariff("0.95") == Decimal(string: "0.95"))
    #expect(AppSettings.parseTariff("R$ 1,02") == Decimal(string: "1.02"))
    #expect(AppSettings.parseTariff("") == nil)
    #expect(AppSettings.parseTariff("abc") == nil)
    #expect(AppSettings.parseTariff("-1") == nil)
    #expect(AppSettings.parseTariff("0") == nil)
}

@Test func settingsDefaultsAndPersistence() {
    let suite = "armac-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    let store = SettingsStore(defaults: defaults)
    let first = store.load()
    #expect(first.tariff == Decimal(string: "0.95"))
    #expect(first.launchAtLogin == false)
    #expect(UUID(uuidString: first.clientID) != nil)
    #expect(store.load().clientID == first.clientID)

    var changed = first
    changed.tariff = Decimal(string: "1.10")
    changed.launchAtLogin = true
    store.save(changed)
    #expect(SettingsStore(defaults: defaults).load() == changed)
}

@Test func oldSettingsDecodeWithoutTV() throws {
    let old = Data(#"{"tariff":"0.95","launchAtLogin":true,"clientID":"C1"}"#.utf8)
    let s = try JSONDecoder().decode(AppSettings.self, from: old)
    #expect(s.tvHost == nil)
    #expect(s.tvMACs.isEmpty)
    #expect(s.launchAtLogin)
}

@Test func tvSettingsRoundTripAndBadValuesAreIgnored() throws {
    var s = AppSettings(clientID: "C1")
    s.tvHost = "192.0.2.10"
    s.tvMACs = ["AA:BB:CC:00:00:01"]
    let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
    #expect(back == s)

    let bad = Data(#"{"clientID":"C1","tvHost":5,"tvMACs":"x"}"#.utf8)
    let tolerant = try JSONDecoder().decode(AppSettings.self, from: bad)
    #expect(tolerant.tvHost == nil)
    #expect(tolerant.tvMACs.isEmpty)
}

/// Ar e TV gravam no mesmo lugar: um não pode apagar o que o outro gravou.
@Test func updateKeepsOtherFields() {
    let suite = "armac-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = SettingsStore(defaults: defaults)
    _ = store.load()
    store.update { $0.tvHost = "192.0.2.10" }
    let after = store.update { $0.launchAtLogin = true }
    #expect(after.tvHost == "192.0.2.10")
    #expect(store.load().tvHost == "192.0.2.10")
    #expect(store.load().launchAtLogin)
}
