import Foundation
import DealCore

/// 存在这台设备上的东西：名字、设备编号、匹配战绩、进过的房间的座位凭证（断线 / 重开 App 后回到原座位）
enum Profile {
    private static let d = UserDefaults.standard

    static var name: String {
        get { d.string(forKey: "md.name") ?? "" }
        set { d.set(String(newValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16)), forKey: "md.name") }
    }

    /// 起名字：没填就用「玩家 + 三位数」
    static var displayName: String {
        if !name.isEmpty { return name }
        if let n = d.string(forKey: "md.autoName") { return n }
        let n = "玩家\(Int.random(in: 100...999))"
        d.set(n, forKey: "md.autoName")
        return n
    }

    /// 这台设备的编号（只用于匹配时别把自己配给自己）
    static var pid: String {
        if let p = d.string(forKey: "md.pid") { return p }
        let p = GameSession.randomHex(12)
        d.set(p, forKey: "md.pid")
        return p
    }

    static var matchRecord: API.MatchRecord {
        get {
            guard let data = d.data(forKey: "md.mrec"), let r = try? JSONDecoder().decode(API.MatchRecord.self, from: data) else { return API.MatchRecord() }
            return r
        }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "md.mrec") }
    }

    /// 服务器算好的战绩（对 AI 的局）
    static func adoptRecord(_ rec: JSONValue, key: String) {
        var r = matchRecord
        r.g = rec["g"]?.int ?? r.g
        r.w = rec["w"]?.int ?? r.w
        r.streak = rec["streak"]?.int ?? r.streak
        r.last = key
        matchRecord = r
    }

    /// 自己记一局匹配的输赢（服务器没给时）
    static func recordMatch(won: Bool, key: String) {
        var r = matchRecord
        guard r.last != key else { return }
        r.g += 1
        if won { r.w += 1 }
        r.streak = won ? max(1, r.streak + 1) : min(-1, r.streak - 1)
        r.last = key
        matchRecord = r
    }

    // MARK: 座位

    struct SavedSeat: Codable, Equatable {
        let roomId: String
        let seat: Int
        let token: String
        let at: Date
    }

    static var seats: [SavedSeat] {
        get {
            guard let data = d.data(forKey: "md.seats"), let s = try? JSONDecoder().decode([SavedSeat].self, from: data) else { return [] }
            return s
        }
        set { d.set(try? JSONEncoder().encode(Array(newValue.prefix(12))), forKey: "md.seats") }
    }

    static func remember(roomId: String, seat: Int, token: String) {
        var s = seats.filter { $0.roomId != roomId }
        s.insert(SavedSeat(roomId: roomId, seat: seat, token: token, at: Date()), at: 0)
        seats = s
    }

    static func seat(for roomId: String) -> SavedSeat? { seats.first { $0.roomId == roomId } }

    static func forget(_ roomId: String) { seats = seats.filter { $0.roomId != roomId } }

    /// 上次没打完的那一局（一天以内）
    static var lastSeat: SavedSeat? {
        guard let s = seats.first, Date().timeIntervalSince(s.at) < 86_400 else { return nil }
        return s
    }

    // MARK: 设置

    /// 规则：balanced（平衡，先手第一回合不摸牌）/ official（官方）
    static var preset: String {
        get { d.string(forKey: "md.preset") ?? "balanced" }
        set { d.set(newValue, forKey: "md.preset") }
    }

    static var haptics: Bool {
        get { d.object(forKey: "md.haptics") as? Bool ?? true }
        set { d.set(newValue, forKey: "md.haptics") }
    }

    /// 自动理牌（网页端默认开）
    static var autoSort: Bool {
        get { d.object(forKey: "md.autoSort") as? Bool ?? true }
        set { d.set(newValue, forKey: "md.autoSort") }
    }

    static var sound: Bool {
        get { d.object(forKey: "md.sound") as? Bool ?? true }
        set { d.set(newValue, forKey: "md.sound") }
    }
}
