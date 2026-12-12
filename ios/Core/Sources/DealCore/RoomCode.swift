import Foundation

/// 房间码：6 位，字母表去掉了容易看错的 0 O 1 I（和服务器的 ROOM_ALPHABET 一样）
public enum RoomCode {
    public static let alphabet: [Character] = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    /// 合法的房间码：^[A-HJ-NP-Z2-9]{6}$
    public static func isValid(_ code: String) -> Bool {
        code.count == 6 && code.allSatisfy { alphabet.contains($0) }
    }

    /// 输入框里的东西 → 房间码。大小写、空格、横线都行，也可以直接粘贴整条邀请链接（…#/K7PX2M 或 …?room=K7PX2M）。
    /// 和网页端的 parseCode 一样；认不出来返回 nil
    public static func parse(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var found: String?
        if let re = try? NSRegularExpression(pattern: "(?:#/?|[?&]room=)([A-Za-z0-9]{6})(?![A-Za-z0-9])"),
           let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range(at: 1), in: t) {
            found = String(t[r])
        }
        if found == nil {
            let squeezed = t.filter { !$0.isWhitespace && $0 != "-" }
            if squeezed.count == 6, squeezed.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { found = squeezed }
        }
        guard let code = found?.uppercased(), isValid(code) else { return nil }
        return code
    }

    /// 6 位房间码 → 30 位整数（每位 5 位，第一位在最高位）
    public static func pack(_ code: String) -> UInt32? {
        guard isValid(code) else { return nil }
        var v: UInt32 = 0
        for ch in code {
            guard let i = alphabet.firstIndex(of: ch) else { return nil }
            v = v << 5 | UInt32(i)
        }
        return v
    }

    public static func unpack(_ value: UInt32) -> String {
        var chars: [Character] = []
        for k in (0..<6).reversed() { chars.append(alphabet[Int((value >> (UInt32(k) * 5)) & 31)]) }
        return String(chars)
    }
}

/// 粒子码（CPC）里装的房间。CPC 一团码带 56 位：24 位 id + 32 位 secret。这里排成
///   8 位游戏标记 | 30 位房间码 | 18 位随机数
/// 标记让别的 Cuven 粒子码（比如登录用的）扫进来时认得出不是房间；随机数让同一个房间每次显示的粒子团都不一样，
/// 也保证 secret 不为 0（解码器把全 0 当成没读到）。
public enum RoomPairCode {
    public static let tag: UInt64 = 0xD7

    public static func encode(room: String, nonce: UInt32) -> (id: UInt32, secret: UInt32)? {
        guard let r = RoomCode.pack(room) else { return nil }
        let n = UInt64(nonce & 0x3FFFF) == 0 ? 1 : UInt64(nonce & 0x3FFFF)
        let payload = tag << 48 | UInt64(r) << 18 | n
        return (UInt32(truncatingIfNeeded: payload >> 32), UInt32(truncatingIfNeeded: payload))
    }

    public static func decode(id: UInt32, secret: UInt32) -> String? {
        let payload = UInt64(id & 0xFFFFFF) << 32 | UInt64(secret)
        guard payload >> 48 == tag else { return nil }
        return RoomCode.unpack(UInt32((payload >> 18) & 0x3FFF_FFFF))
    }

    /// 随机的 18 位数（不为 0）
    public static func randomNonce() -> UInt32 {
        UInt32.random(in: 1..<(1 << 18))
    }
}
