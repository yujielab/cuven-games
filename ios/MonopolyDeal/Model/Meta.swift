import Foundation

/// 一张牌的固定信息（服务器 /api/meta 的 cards，编号 = 下标）
struct CardMeta: Decodable, Identifiable, Hashable {
    let id: Int
    let type: String          // money | property | wild | action | rent
    let value: Int
    let en: String
    let zh: String
    let face: String
    let color: String?        // 单色地产
    let colors: [String]?     // 双色 / 全色多功能地产、租金卡
    let any: Bool?            // 全色
    let action: String?       // 行动卡种类

    var isMoney: Bool { type == "money" }
    var isProperty: Bool { type == "property" || type == "wild" }
    var isWild: Bool { type == "wild" }
    var isRent: Bool { type == "rent" }
    var isAction: Bool { type == "action" }
    var isBuilding: Bool { action == "house" || action == "hotel" }
    /// 能当成哪几种颜色
    var propertyColors: [String] { color.map { [$0] } ?? colors ?? [] }
}

struct ColorMeta: Decodable, Hashable {
    let zh: String
    let en: String
    let size: Int
    let rent: [Int]
    let value: Int
    let buildable: Bool
    let hex: String
    let key: String
}

struct ActionMeta: Decodable, Hashable {
    let zh: String
    let en: String
    let value: Int
    let count: Int
    let text: String
    let custom: Bool?
}

/// 整副牌的规则数据。App 里带了一份（Resources/meta.json，和服务器同一个引擎导出），启动后再从服务器取一次，以服务器的为准
struct Meta: Decodable {
    let cards: [CardMeta]
    let colors: [String: ColorMeta]
    let colorKeys: [String]
    let actions: [String: ActionMeta]
    let houseBonus: Int
    let hotelBonus: Int

    static let bundled: Meta = {
        guard let url = Bundle.main.url(forResource: "meta", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let meta = try? JSONDecoder().decode(Meta.self, from: data) else {
            fatalError("App 里缺 meta.json")
        }
        return meta
    }()

    /// 现在用的那份（启动时是 App 里带的，取到服务器的就换掉）
    nonisolated(unsafe) static var current: Meta = .bundled

    func card(_ id: Int) -> CardMeta? {
        if cards.indices.contains(id), cards[id].id == id { return cards[id] }
        return cards.first { $0.id == id }
    }

    func color(_ key: String?) -> ColorMeta? { key.flatMap { colors[$0] } }

    func colorName(_ key: String?) -> String { color(key)?.zh ?? (key ?? "") }

    func value(_ id: Int) -> Int { card(id)?.value ?? 0 }

    func total(_ ids: [Int]) -> Int { ids.reduce(0) { $0 + value($1) } }
}

/// 写在牌上 / 钱上的金额：5 → "$5M"
func money(_ m: Int) -> String { "$\(m)M" }
