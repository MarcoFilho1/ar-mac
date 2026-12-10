import Foundation

/// ThinQAPI falso para o modo demonstração: dados embutidos, comandos mudam o estado em memória.
public final class DemoThinQ: ThinQAPI, @unchecked Sendable {
    public static let deviceID = "DEMO-1"

    private let lock = NSLock()
    private var current: JSONValue

    public init() {
        current = Self.decode(Self.stateJSON)
    }

    public func devices() async throws -> JSONValue { Self.decode(Self.devicesJSON) }
    public func profile(_ id: String) async throws -> JSONValue { Self.decode(Self.profileJSON) }
    public func state(_ id: String) async throws -> JSONValue { lock.withLock { current } }
    public func energyProfile(_ id: String) async throws -> JSONValue { Self.decode(Self.energyProfileJSON) }

    /// Mesmo formato da API, com valores fixos para cada dia/mês pedido.
    public func energyUsage(_ id: String, period: EnergyPeriod, start: String, end: String) async throws -> JSONValue {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let format = period == .daily ? "yyyyMMdd" : "yyyyMM"
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        guard var day = f.date(from: start), let last = f.date(from: end) else { return .null }
        var list: [JSONValue] = []
        var i = 0
        while day <= last {
            let wh = period == .daily ? 600 + (i * 137) % 700 : 18_000 + (i * 2_311) % 12_000
            list.append(.object(["usedDate": .string(f.string(from: day)), "energyUsage": .number(Double(wh))]))
            day = calendar.date(byAdding: period == .daily ? .day : .month, value: 1, to: day)!
            i += 1
        }
        return .object(["result": .object(["dataList": .array(list)])])
    }

    public func control(_ id: String, _ payload: ControlPayload) async throws {
        lock.withLock {
            guard case .object(var root) = current else { return }
            for (resource, props) in payload {
                guard case .object(var section)? = root[resource] else {
                    root[resource] = .object(props)
                    continue
                }
                section.merge(props) { _, new in new }
                Self.normalize(resource, &section, props)
                root[resource] = .object(section)
            }
            current = .object(root)
        }
    }

    /// Imita o aparelho real nos campos que o app lê.
    private static func normalize(_ resource: String, _ s: inout [String: JSONValue], _ props: [String: JSONValue]) {
        switch resource {
        case "airFlow":
            if props["windStrength"]?.string == "AUTO" {
                s["windStep"] = nil
                s["windStrengthDetail"] = .string("NATURE")
            } else if let step = props["windStep"]?.int {
                let names = ["LOW", "LOW_MID", "MID", "MID_HIGH", "HIGH"]
                s["windStrengthDetail"] = .string(names[max(0, min(4, step - 1))])
                s["windStrength"] = .string(["LOW", "LOW", "MID", "HIGH", "HIGH"][max(0, min(4, step - 1))])
            }
        case "temperature":
            if let t = props["targetTemperature"] { s["targetTemperature"] = t }
        case "timer":
            if props["absoluteHourToStop"] != nil { s["absoluteStopTimer"] = .string("SET") }
            if props["absoluteHourToStart"] != nil { s["absoluteStartTimer"] = .string("SET") }
        default:
            break
        }
    }

    private static func decode(_ text: String) -> JSONValue {
        (try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) ?? .null
    }

    private static let devicesJSON = """
    [{"deviceId": "DEMO-1",
      "deviceInfo": {"alias": "Ar-condicionado", "deviceType": "DEVICE_AIR_CONDITIONER",
                     "modelName": "RAC_0B0001_WW", "reportable": true}}]
    """

    private static let stateJSON = """
    {"airConJobMode": {"currentJobMode": "COOL"},
     "airFlow": {"windStep": 3, "windStrength": "MID", "windStrengthDetail": "MID"},
     "display": {"light": "ON"},
     "operation": {"airConOperationMode": "POWER_ON"},
     "runState": {"currentState": "NORMAL"},
     "temperature": {"currentTemperature": 27.5, "maxTargetTemperature": 30, "minTargetTemperature": 16,
                     "targetTemperature": 24, "unit": "C"},
     "timer": {"absoluteStartTimer": "UNSET", "absoluteStopTimer": "UNSET"},
     "windDirection": {"rotateUpDown": false}}
    """

    private static let profileJSON = """
    {"property": {
      "airConJobMode": {"currentJobMode": {"mode": ["r", "w"], "type": "enum",
                        "value": {"r": ["AIR_DRY", "FAN", "COOL"], "w": ["AIR_DRY", "FAN", "COOL"]}}},
      "operation": {"airConOperationMode": {"mode": ["r", "w"], "type": "enum",
                    "value": {"r": ["POWER_ON", "POWER_OFF"], "w": ["POWER_ON", "POWER_OFF"]}}},
      "temperature": {"targetTemperature": {"mode": ["r", "w"], "type": "range",
                      "value": {"r": {"min": 16, "max": 30, "step": 0.5}, "w": {"min": 16, "max": 30, "step": 0.5}}}}
    }}
    """

    private static let energyProfileJSON = """
    {"result": {"property": ["energyUsage"]}, "resultCode": "0000"}
    """
}
