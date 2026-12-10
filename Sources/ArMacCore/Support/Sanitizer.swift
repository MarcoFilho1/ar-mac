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
        if key == "alias", case .string = value { return .string("Ar-condicionado") }
        guard let prefix = prefix(for: key) else { return clean(value, session: session) }
        switch value {
        case .string, .number:
            return replace(value, prefix: prefix, session: session) ?? value
        case .array(let items):
            // Lista de identificadores (por exemplo `deviceIds`): troca cada valor solto.
            return .array(items.map { replace($0, prefix: prefix, session: session) ?? clean($0, session: session) })
        default:
            return clean(value, session: session)
        }
    }

    private static func replace(_ value: JSONValue, prefix: String, session: Session) -> JSONValue? {
        switch value {
        case .string(let s): return .string(session.replacement(for: s, prefix: prefix))
        case .number(let n): return .string(session.replacement(for: String(n), prefix: prefix))
        default: return nil
        }
    }

    /// Prefixo da troca para chaves de identificador; `nil` para as outras.
    /// Sem diferença de maiúsculas: "id", "...id", "...ids" e "...No" (como `userNo`).
    private static func prefix(for key: String) -> String? {
        let lower = key.lowercased()
        switch lower {
        case "deviceid", "deviceids": return "DEVICE"
        case "serialno": return "SERIAL"
        case "groupid", "groupids": return "GROUP"
        default:
            let isID = lower == "id" || lower.hasSuffix("id") || lower.hasSuffix("ids")
                || lower == "no" || key.hasSuffix("No")
            return isID ? "ID" : nil
        }
    }
}
