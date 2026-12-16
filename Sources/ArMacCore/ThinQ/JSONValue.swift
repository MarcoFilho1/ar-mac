import Foundation

/// Valor JSON genérico para ler e escrever o estado do aparelho LG.
public enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let x):
            if x == x.rounded(), abs(x) < 1e15 { try c.encode(Int(x)) } else { try c.encode(x) }
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    public var string: String? { if case .string(let s) = self { return s } else { return nil } }
    public var double: Double? { if case .number(let d) = self { return d } else { return nil } }
    public var int: Int? { double.flatMap { Int(exactly: $0) } }
    public var bool: Bool? { if case .bool(let b) = self { return b } else { return nil } }

    public subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] } else { return nil }
    }
}

/// Payload de controle: recurso → propriedades.
public typealias ControlPayload = [String: [String: JSONValue]]

/// Une payloads por recurso; em chave repetida, vale a última.
public func merge(_ parts: [ControlPayload]) -> ControlPayload {
    var out: ControlPayload = [:]
    for part in parts {
        for (resource, props) in part {
            out[resource, default: [:]].merge(props) { _, new in new }
        }
    }
    return out
}
