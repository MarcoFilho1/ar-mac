import Foundation

/// Troca identificadores da conta por valores genéricos, para gravar fixtures sem dados pessoais.
public enum Sanitizer {
    /// Guarda o mapeamento original → troca; o mesmo valor recebe sempre a mesma troca.
    public final class Session: @unchecked Sendable {
        private let lock = NSLock()
        private var map: [String: String] = [:]
        private var counters: [String: Int] = [:]

        public init() {}

        func replacement(for original: String, prefix: String) -> String {
            lock.lock(); defer { lock.unlock() }
            let key = prefix + "\u{0}" + original
            if let known = map[key] { return known }
            let n = (counters[prefix] ?? 0) + 1
            counters[prefix] = n
            let new = "\(prefix)-\(n)"
            map[key] = new
            return new
        }
    }

    public static let shared = Session()

    public static func clean(_ value: JSONValue, session: Session = shared) -> JSONValue {
        switch value {
        case .object(let o):
            var out: [String: JSONValue] = [:]
            for (key, v) in o { out[key] = cleanMember(key: key, value: v, session: session) }
            return .object(out)
        case .array(let a):
            return .array(a.map { clean($0, session: session) })
        default:
            return value
        }
    }

    private static func cleanMember(key: String, value: JSONValue, session: Session) -> JSONValue {
        let original: String
        switch value {
        case .string(let s): original = s
        case .number(let n): original = String(n)
        default: return clean(value, session: session)
        }
        switch key {
        case "alias": return .string("Ar-condicionado")
        case "deviceId": return .string(session.replacement(for: original, prefix: "DEVICE"))
        case "serialNo": return .string(session.replacement(for: original, prefix: "SERIAL"))
        case "groupId": return .string(session.replacement(for: original, prefix: "GROUP"))
        default:
            if key == "id" || key.hasSuffix("Id") {
                return .string(session.replacement(for: original, prefix: "ID"))
            }
            return value
        }
    }
}
