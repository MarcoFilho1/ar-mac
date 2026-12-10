import Foundation

/// Mudança pedida ao aparelho.
public enum ACChange: Equatable, Sendable, Codable {
    case power(Bool)
    case mode(ACMode)
    case target(Double)
    case fan(FanSetting)
    case swing(Bool)
    case light(Bool)
    case startAt(HourMinute)
    case stopAt(HourMinute)
    case cancelStart
    case cancelStop
    case sleep(minutes: Int)
    case cancelSleep

    public var isValid: Bool {
        switch self {
        case .target(let t): return (16...30).contains(t) && (t * 2).rounded() == t * 2
        case .fan(.level(let n)): return (1...5).contains(n)
        case .startAt(let h), .stopAt(let h): return (0...23).contains(h.hour) && (0...59).contains(h.minute)
        case .sleep(let m): return m >= 1
        default: return true
        }
    }
}

/// Uma parte de payload por mudança válida, na ordem fixa; o chamador junta com `merge`.
public func controlPayloads(for changes: [ACChange], currentMode: ACMode?) -> [ControlPayload] {
    let valid = changes.filter(\.isValid)
    var requestedMode: ACMode?
    for case .mode(let m) in valid { requestedMode = m }
    let effectiveMode = requestedMode ?? currentMode

    func rank(_ c: ACChange) -> Int {
        switch c {
        case .power: return 0
        case .mode: return 1
        case .target: return 2
        case .fan: return 3
        case .swing: return 4
        case .light: return 5
        case .startAt, .cancelStart: return 6
        case .stopAt, .cancelStop: return 7
        case .sleep, .cancelSleep: return 8
        }
    }
    let ordered = valid.enumerated().sorted {
        (rank($0.element), $0.offset) < (rank($1.element), $1.offset)
    }.map(\.element)

    return ordered.map { change in
        switch change {
        case .power(let on):
            return ["operation": ["airConOperationMode": .string(on ? "POWER_ON" : "POWER_OFF")]]
        case .mode(let m):
            return ["airConJobMode": ["currentJobMode": .string(m.rawValue)]]
        case .target(let t):
            let key = effectiveMode == .cool ? "coolTargetTemperature" : "targetTemperature"
            return ["temperature": [key: .number(t), "unit": .string("C")]]
        case .fan(let f):
            return f.payload
        case .swing(let on):
            return ["windDirection": ["rotateUpDown": .bool(on)]]
        case .light(let on):
            return ["display": ["light": .string(on ? "ON" : "OFF")]]
        case .startAt(let h):
            return ["timer": ["absoluteHourToStart": .number(Double(h.hour)),
                              "absoluteMinuteToStart": .number(Double(h.minute))]]
        case .stopAt(let h):
            return ["timer": ["absoluteHourToStop": .number(Double(h.hour)),
                              "absoluteMinuteToStop": .number(Double(h.minute))]]
        case .cancelStart:
            return ["timer": ["absoluteStartTimer": .string("UNSET")]]
        case .cancelStop:
            return ["timer": ["absoluteStopTimer": .string("UNSET")]]
        case .sleep(let minutes):
            return ["sleepTimer": ["relativeHourToStop": .number(Double(minutes / 60)),
                                   "relativeMinuteToStop": .number(Double(minutes % 60))]]
        case .cancelSleep:
            return ["sleepTimer": ["relativeStopTimer": .string("UNSET")]]
        }
    }
}
