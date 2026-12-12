import Foundation

/// 规范化 JSON + 校验值，和服务器（monopoly-deal-worker.js 的 canon / hashOf）逐字节一致：
///   · 对象的键按 UTF-16 码元排序（JS 数组默认的 sort）；
///   · 基本类型照 JSON.stringify 的写法（数字按 JS 的 Number → String，字符串按 JSON.stringify 的转义）；
///   · 校验值是对规范化文本的 UTF-16 码元做 FNV-1a 32 位，再写成 36 进制。
public enum Canonical {
    public static func string(_ v: JSONValue) -> String {
        var out = String()
        out.reserveCapacity(8192)
        write(v, into: &out)
        return out
    }

    public static func hash(_ v: JSONValue) -> String {
        hash(text: string(v))
    }

    public static func hash(text: String) -> String {
        var h: UInt32 = 0x811c9dc5
        for u in text.utf16 {
            h ^= UInt32(u)
            h = h &* 0x01000193
        }
        return String(h, radix: 36)
    }

    static func write(_ v: JSONValue, into out: inout String) {
        switch v {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += jsNumber(n)
        case .string(let s): writeString(s, into: &out)
        case .array(let a):
            out += "["
            var first = true
            for x in a {
                if !first { out += "," }
                first = false
                write(x, into: &out)
            }
            out += "]"
        case .object(let o):
            out += "{"
            var first = true
            for k in o.keys.sorted(by: utf16Less) {
                if !first { out += "," }
                first = false
                writeString(k, into: &out)
                out += ":"
                write(o[k]!, into: &out)
            }
            out += "}"
        }
    }

    /// JS 的默认排序：按 UTF-16 码元逐个比
    public static func utf16Less(_ a: String, _ b: String) -> Bool {
        a.utf16.lexicographicallyPrecedes(b.utf16)
    }

    /// JSON.stringify 对字符串的写法：引号、反斜杠、控制字符转义（\u 后面是小写十六进制），其余原样
    static func writeString(_ s: String, into out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0..<0x20:
                let h = String(u.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - h.count) + h
            default:
                out.unicodeScalars.append(u)
            }
        }
        out += "\""
    }

    /// JS 的 Number → String（ECMAScript Number::toString，基数 10）。
    /// 先拿到最短的、能原样读回的十进制数字（Swift 的 description 和 JS 一样取最短），再按 JS 的规则摆小数点和指数。
    public static func jsNumber(_ d: Double) -> String {
        if d.isNaN || d.isInfinite { return "null" } // JSON.stringify 把它们写成 null
        if d == 0 { return "0" }                      // 包括 -0
        if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }

        var s = d.description
        var negative = false
        if s.hasPrefix("-") { negative = true; s.removeFirst() }
        var mantissa = s
        var exponent = 0
        if let e = s.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mantissa = String(s[..<e])
            exponent = Int(s[s.index(after: e)...]) ?? 0
        }
        let parts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        let fracPart = parts.count > 1 ? String(parts[1]) : ""
        var digits = Array(intPart + fracPart)
        var n = intPart.count + exponent // 小数点在第 n 位数字之后
        while digits.count > 1, digits.first == "0" { digits.removeFirst(); n -= 1 }
        while digits.count > 1, digits.last == "0" { digits.removeLast() }
        let k = digits.count
        let ds = String(digits)
        var r: String
        if k <= n && n <= 21 {
            r = ds + String(repeating: "0", count: n - k)
        } else if 0 < n && n <= 21 {
            r = String(digits[0..<n]) + "." + String(digits[n...])
        } else if -6 < n && n <= 0 {
            r = "0." + String(repeating: "0", count: -n) + ds
        } else {
            let e = n - 1
            let es = (e < 0 ? "-" : "+") + String(abs(e))
            r = k == 1 ? ds + "e" + es : String(digits[0]) + "." + String(digits[1...]) + "e" + es
        }
        return negative ? "-" + r : r
    }
}
