import Foundation

/// 服务器的 JSON 增量（diffJson）打到上一份局面上：
///   { "$": 新值 }        整个换掉
///   { "x": 1 }           删掉这个键（出现在 o 里）
///   { "o": { 键: 增量 } } 对象逐键
///   { "a": { 下标: 增量 } } 等长数组逐项（长度变了服务器会直接发 $）
/// 和网页端的 patchJson 一样：不改原值，返回新值。
public enum JSONPatch {
    public static func apply(_ base: JSONValue?, _ patch: JSONValue?) -> JSONValue? {
        guard let patch, case .object(let p) = patch else { return base }
        if let whole = p["$"] { return whole }
        if let o = p["o"], o.truthy {
            var r: [String: JSONValue] = base?.object ?? [:]
            for (k, sub) in o.object ?? [:] {
                if sub["x"]?.truthy == true {
                    r.removeValue(forKey: k)
                } else {
                    r[k] = apply(base?[k], sub) ?? .null
                }
            }
            return .object(r)
        }
        if let a = p["a"], a.truthy {
            guard var r = base?.array else { return base }
            for (k, sub) in a.object ?? [:] {
                guard let i = Int(k), i >= 0 else { continue }
                let v = apply(r.indices.contains(i) ? r[i] : nil, sub) ?? .null
                if i < r.count {
                    r[i] = v
                } else {
                    // JS 给超出长度的下标赋值会补洞（undefined）；服务器不会这么发，补 null 兜底
                    while r.count < i { r.append(.null) }
                    r.append(v)
                }
            }
            return .array(r)
        }
        return base
    }
}
