import Foundation

/// 服务器发来的任意 JSON。局面要按增量补丁改、还要算校验值，所以网络层先拿到这棵树，
/// 展示层再从树里解出有类型的模型（`decode(_:)`）。
/// 数字一律按 Double 存：局面里都是整数，2^53 以内精确。
public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
}

// MARK: - 编解码

extension JSONValue: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        // 顺序要紧：JSONDecoder 不会把 1 当成 true，也不会把 true 当成 1，先试布尔再试数字不会认错
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "不是合法的 JSON 值")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n):
            // 整数按整数写出去（服务器只认整数的编号、金额）
            if n.isFinite, n == n.rounded(), abs(n) < 9.0e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    /// 解析一条消息
    public static func parse(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    public static func parse(_ text: String) throws -> JSONValue {
        try parse(Data(text.utf8))
    }

    /// 编成 JSON 数据（键的顺序不固定；要稳定的写法用 `Canonical.string`）
    public func data() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// 从这棵树解出有类型的模型
    public func decode<T: Decodable>(_ type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: data())
    }

    /// 从任意可编码的值建一棵树（发动作、测试用）
    public static func from<T: Encodable>(_ value: T) throws -> JSONValue {
        try parse(JSONEncoder().encode(value))
    }
}

// MARK: - 取值

public extension JSONValue {
    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    subscript(index: Int) -> JSONValue? {
        if case .array(let a) = self, a.indices.contains(index) { return a[index] }
        return nil
    }

    var isNull: Bool { if case .null = self { return true }; return false }

    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }

    var double: Double? { if case .number(let n) = self { return n }; return nil }

    var int: Int? {
        if case .number(let n) = self, n.isFinite, n == n.rounded(), abs(n) < 9.0e15 { return Int(n) }
        return nil
    }

    var string: String? { if case .string(let s) = self { return s }; return nil }

    var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }

    var object: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }

    /// JS 里的「真值」（补丁里的 `x: 1` 用的是这个判断）
    var truthy: Bool {
        switch self {
        case .null: return false
        case .bool(let b): return b
        case .number(let n): return n != 0 && !n.isNaN
        case .string(let s): return !s.isEmpty
        case .array, .object: return true
        }
    }
}

// MARK: - 字面量

extension JSONValue: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(nilLiteral: ()) { self = .null }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(stringLiteral value: String) { self = .string(value) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        var o: [String: JSONValue] = [:]
        for (k, v) in elements { o[k] = v }
        self = .object(o)
    }
}
