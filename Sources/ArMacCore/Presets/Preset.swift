import Foundation

/// Conjunto de mudanças aplicado de uma vez.
public struct Preset: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var changes: [ACChange]
    public var quickCoolTarget: Double?
    /// Se definido, desliga o ar daqui a esse número de minutos (timer por horário).
    public var stopAfterMinutes: Int?

    public init(id: UUID, name: String, symbol: String, changes: [ACChange],
                quickCoolTarget: Double? = nil, stopAfterMinutes: Int? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.changes = changes
        self.quickCoolTarget = quickCoolTarget
        self.stopAfterMinutes = stopAfterMinutes
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, symbol, changes, quickCoolTarget, stopAfterMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        symbol = try c.decode(String.self, forKey: .symbol)
        changes = try c.decode([ACChange].self, forKey: .changes)
        quickCoolTarget = try c.decodeIfPresent(Double.self, forKey: .quickCoolTarget)
        stopAfterMinutes = try c.decodeIfPresent(Int.self, forKey: .stopAfterMinutes)
    }

    /// `changes` mais o desligamento por horário, se o preset tiver `stopAfterMinutes`.
    public func changesToApply(now: Date, calendar: Calendar) -> [ACChange] {
        guard let minutes = stopAfterMinutes else { return changes }
        return changes + [.stopAt(TimerPlanner.stopTime(afterMinutes: minutes, now: now, calendar: calendar))]
    }

    public static let defaults: [Preset] = [
        Preset(id: UUID(uuidString: "A1B2C3D4-0001-4000-8000-00000000A001")!,
               name: "Sono", symbol: "moon.zzz",
               changes: [.power(true), .mode(.cool), .target(25), .fan(.level(1)), .light(false)],
               stopAfterMinutes: 480),
        Preset(id: UUID(uuidString: "A1B2C3D4-0002-4000-8000-00000000A002")!,
               name: "Frio máximo", symbol: "snowflake",
               changes: [.power(true), .mode(.cool), .target(16), .fan(.level(5)), .swing(true)]),
        Preset(id: UUID(uuidString: "A1B2C3D4-0003-4000-8000-00000000A003")!,
               name: "Eco", symbol: "leaf",
               changes: [.power(true), .mode(.cool), .target(26), .fan(.auto)]),
        Preset(id: UUID(uuidString: "A1B2C3D4-0004-4000-8000-00000000A004")!,
               name: "Resfriamento rápido", symbol: "bolt",
               changes: [], quickCoolTarget: 23),
    ]
}

/// Guarda os presets em JSON (`~/Library/Application Support/ar-mac/presets.json` no app).
public final class PresetStore: @unchecked Sendable {
    private let fileURL: URL

    public init(fileURL: URL) { self.fileURL = fileURL }

    /// Presets salvos; os padrões se o arquivo não existir ou estiver quebrado.
    public func load() -> [Preset] {
        guard let data = try? Data(contentsOf: fileURL),
              let presets = try? JSONDecoder().decode([Preset].self, from: data) else {
            return Preset.defaults
        }
        return presets
    }

    public func save(_ presets: [Preset]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(presets).write(to: fileURL, options: .atomic)
    }
}
