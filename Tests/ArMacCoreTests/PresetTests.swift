import Foundation
import Testing
@testable import ArMacCore

private func fortaleza() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    return c
}

private func tempFile() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("armac-presets-\(UUID().uuidString)")
        .appendingPathComponent("presets.json")
}

@Test func defaultPresetsMatchSpec() {
    let d = Preset.defaults
    #expect(d.map(\.name) == ["Sono", "Frio máximo", "Eco", "Resfriamento rápido"])
    #expect(d.map(\.symbol) == ["moon.zzz", "snowflake", "leaf", "bolt"])
    #expect(d[0].changes == [.power(true), .mode(.cool), .target(25), .fan(.level(1)), .light(false)])
    #expect(d[0].stopAfterMinutes == 480)
    #expect(d[1].changes == [.power(true), .mode(.cool), .target(16), .fan(.level(5)), .swing(true)])
    #expect(d[2].changes == [.power(true), .mode(.cool), .target(26), .fan(.auto)])
    #expect(d[3].quickCoolTarget == 23)
    #expect(d[3].changes == [])
    #expect(d[1...].allSatisfy { $0.stopAfterMinutes == nil })
    #expect(Set(d.map(\.id)).count == 4)
}

@Test func defaultIdsAreStable() {
    #expect(Preset.defaults.map(\.id) == Preset.defaults.map(\.id))
    #expect(Preset.defaults[0].id == UUID(uuidString: "A1B2C3D4-0001-4000-8000-00000000A001"))
}

@Test func sleepPresetAddsStopAt() {
    var c = fortaleza()
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    let now = DateComponents(calendar: c, year: 2026, month: 12, day: 10, hour: 22, minute: 30).date!
    let changes = Preset.defaults[0].changesToApply(now: now, calendar: c)
    #expect(changes.last == .stopAt(HourMinute(hour: 6, minute: 30)))
    #expect(changes.count == Preset.defaults[0].changes.count + 1)
    #expect(Preset.defaults[1].changesToApply(now: now, calendar: c) == Preset.defaults[1].changes)
}

@Test func decodesOldFileWithoutStopAfterMinutes() throws {
    let json = """
    {"id":"A1B2C3D4-0001-4000-8000-00000000A001","name":"X","symbol":"leaf","changes":[]}
    """
    let p = try JSONDecoder().decode(Preset.self, from: Data(json.utf8))
    #expect(p.stopAfterMinutes == nil)
    #expect(p.quickCoolTarget == nil)
}

@Test func storeRoundTrips() throws {
    let url = tempFile()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = PresetStore(fileURL: url)
    let custom = [Preset(id: UUID(), name: "Meu", symbol: "star", changes: [.power(true), .target(22)],
                         quickCoolTarget: nil, stopAfterMinutes: 60)]
    try store.save(custom)
    #expect(store.load() == custom)
}

@Test func storeFallsBackToDefaults() throws {
    let url = tempFile()
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = PresetStore(fileURL: url)
    #expect(store.load() == Preset.defaults)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{quebrado".utf8).write(to: url)
    #expect(store.load() == Preset.defaults)
}
