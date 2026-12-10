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
    #expect(first.showTempInMenuBar == true)
    #expect(first.launchAtLogin == false)
    #expect(UUID(uuidString: first.clientID) != nil)
    #expect(store.load().clientID == first.clientID)

    var changed = first
    changed.tariff = Decimal(string: "1.10")
    changed.launchAtLogin = true
    store.save(changed)
    #expect(SettingsStore(defaults: defaults).load() == changed)
}
