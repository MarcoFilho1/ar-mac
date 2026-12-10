import Foundation

/// Preset em edição na janela: um campo por ajuste (`nil` = não muda) e as etiquetas da lista.
public struct PresetDraft: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    /// Inclui "ligar o ar" (`.power(true)`) ao aplicar.
    public var powerOn: Bool
    public var mode: ACMode?
    public var target: Double?
    public var fan: FanSetting?
    public var swing: Bool?
    public var light: Bool?
    public var stopAfterMinutes: Int?
    public var quickCoolTarget: Double?
    /// Mudanças sem campo no editor (desligar, horários): mantidas como estão.
    private var others: [ACChange] = []

    /// Opções de "Desligar depois de", em minutos.
    public static let stopOptions = [30, 60, 90, 120, 180, 240, 360, 480]
    public static let symbols = ["moon.zzz", "snowflake", "leaf", "bolt", "sun.max", "wind", "drop",
                                 "bed.double", "book", "tv", "sofa", "sparkles", "power"]

    public init(_ preset: Preset) {
        id = preset.id
        name = preset.name
        symbol = preset.symbol
        powerOn = false
        stopAfterMinutes = preset.stopAfterMinutes
        quickCoolTarget = preset.quickCoolTarget
        for change in preset.changes {
            switch change {
            case .power(true): powerOn = true
            case .mode(let m): mode = m
            case .target(let t): target = t
            case .fan(let f): fan = f
            case .swing(let on): swing = on
            case .light(let on): light = on
            default: others.append(change)
            }
        }
    }

    /// Mudanças na ordem fixa: ligar, modo, temperatura, ventilação, vento, visor, depois as outras.
    public var preset: Preset {
        var changes: [ACChange] = []
        if powerOn { changes.append(.power(true)) }
        if let mode { changes.append(.mode(mode)) }
        if let target { changes.append(.target(target)) }
        if let fan { changes.append(.fan(fan)) }
        if let swing { changes.append(.swing(swing)) }
        if let light { changes.append(.light(light)) }
        return Preset(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), symbol: symbol,
                      changes: changes + others, quickCoolTarget: quickCoolTarget,
                      stopAfterMinutes: stopAfterMinutes)
    }

    public static func newPreset() -> Preset {
        Preset(id: UUID(), name: "", symbol: "sparkles", changes: [.power(true), .mode(.cool), .target(24)])
    }

    /// Etiquetas da lista: "Frio", "25°", "Ventilação nível 1", "Visor apagado", "Desliga em 8 h".
    public static func chips(_ preset: Preset) -> [String] {
        if let target = preset.quickCoolTarget {
            return ["Força máxima até chegar no alvo", "Alvo " + MenuText.temperature(target), "Depois mantém"]
        }
        var chips: [String] = []
        for change in preset.changes {
            switch change {
            case .power(let on): if !on { chips.append("Desliga o ar") }
            case .mode(let m): chips.append(MenuText.modeTitle(m))
            case .target(let t): chips.append(MenuText.temperature(t))
            case .fan(.level(let n)): chips.append("Ventilação nível \(n)")
            case .fan(.auto): chips.append("Ventilação automática")
            case .swing(let on): chips.append(on ? "Vento circulando" : "Vento parado")
            case .light(let on): chips.append(on ? "Visor aceso" : "Visor apagado")
            case .startAt(let h): chips.append("Liga às " + h.label)
            case .stopAt(let h): chips.append("Desliga às " + h.label)
            case .cancelStart, .cancelStop: break
            }
        }
        if let minutes = preset.stopAfterMinutes { chips.append("Desliga em " + TimerPlanner.optionTitle(minutes)) }
        return chips
    }
}
