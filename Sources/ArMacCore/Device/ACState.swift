import Foundation

public enum ACMode: String, CaseIterable, Sendable, Codable {
    case cool = "COOL"
    case dry = "AIR_DRY"
    case fan = "FAN"

    public var title: String {
        switch self {
        case .cool: return "Frio"
        case .dry: return "Desumidificação"
        case .fan: return "Ventilação"
        }
    }

    public var symbol: String {
        switch self {
        case .cool: return "snowflake"
        case .dry: return "drop"
        case .fan: return "fan"
        }
    }
}

public enum FanSetting: Hashable, Sendable, Codable {
    case level(Int)
    case auto
    case natural

    public var title: String {
        switch self {
        case .level(let n): return "Nível \(n)"
        case .auto: return "Automática"
        case .natural: return "Natural"
        }
    }

    /// Leitura provisória (a Task 5 confirma no aparelho): NATURE vence AUTO; nível só com `windStep`.
    public static func from(airFlow: JSONValue?) -> FanSetting? {
        guard let airFlow else { return nil }
        if airFlow["windStrengthDetail"]?.string == "NATURE" { return .natural }
        if airFlow["windStrength"]?.string == "AUTO" { return .auto }
        if let step = airFlow["windStep"]?.int { return .level(step) }
        return nil
    }

    public var payload: ControlPayload {
        switch self {
        case .level(let n): return ["airFlow": ["windStep": .number(Double(n))]]
        case .auto: return ["airFlow": ["windStrength": .string("AUTO")]]
        case .natural: return ["airFlow": ["windStrengthDetail": .string("NATURE")]]
        }
    }
}

/// Estado lido do aparelho.
public struct ACState: Equatable, Sendable {
    public var power: Bool
    public var mode: ACMode?
    public var target: Double?
    public var room: Double?
    public var fan: FanSetting?
    public var swing: Bool?
    public var light: Bool?
    public var startAt: HourMinute?
    public var stopAt: HourMinute?
    public var sleepSet: Bool
    public var hasError: Bool

    public init(state: JSONValue) {
        power = state["operation"]?["airConOperationMode"]?.string == "POWER_ON"
        mode = state["airConJobMode"]?["currentJobMode"]?.string.flatMap(ACMode.init(rawValue:))
        target = state["temperature"]?["targetTemperature"]?.double
        room = state["temperature"]?["currentTemperature"]?.double
        fan = FanSetting.from(airFlow: state["airFlow"])
        swing = state["windDirection"]?["rotateUpDown"]?.bool
        light = state["display"]?["light"]?.string.map { $0 == "ON" }
        let timer = state["timer"]
        startAt = Self.hourMinute(timer, flag: "absoluteStartTimer", hour: "absoluteHourToStart", minute: "absoluteMinuteToStart")
        stopAt = Self.hourMinute(timer, flag: "absoluteStopTimer", hour: "absoluteHourToStop", minute: "absoluteMinuteToStop")
        sleepSet = state["sleepTimer"]?["relativeStopTimer"]?.string == "SET"
        hasError = state["runState"]?["currentState"]?.string == "ERROR"
    }

    private static func hourMinute(_ timer: JSONValue?, flag: String, hour: String, minute: String) -> HourMinute? {
        guard timer?[flag]?.string == "SET",
              let h = timer?[hour]?.int, let m = timer?[minute]?.int else { return nil }
        return HourMinute(hour: h, minute: m)
    }
}
