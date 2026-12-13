import Foundation
import DealCore

// 服务器发来的局面（引擎的 getView / getOptions，见 monopoly-deal-worker.js）。
// 字段大多写成可选：服务器以后加减字段、或者某种玩法没开时缺字段，都不至于整份解不出来。

// MARK: - 房间

struct RoomInfo: Decodable, Equatable {
    var id: String
    var preset: String?
    var round: Int
    var started: Bool
    var rematch: [Bool]
    var score: [Int]
    var emotes: [Int]?
    var emoteAward: [Bool]?
    var mode: String?          // room | match
    var players: [RoomPlayer?]
    var claimAfter: Double?

    var isMatch: Bool { mode == "match" }

    func player(_ seat: Int) -> RoomPlayer? { players.indices.contains(seat) ? players[seat] : nil }
}

struct RoomPlayer: Decodable, Equatable {
    var name: String
    var online: Bool
    var away: Double?          // 离线多少毫秒
}

/// 现在等谁做哪个决定、还剩多久（毫秒）
struct ClockInfo: Decodable, Equatable {
    var seat: Int?
    var kind: String?
    var total: Double
    var left: Double
}

// MARK: - 局面

struct GameView: Decodable, Equatable {
    var engine: String?
    var viewer: Int?
    var seq: Int
    var phase: String          // play | respond | discard | gameOver
    var activePlayer: Int?
    var turn: Turn
    var deckCount: Int
    var discardCount: Int
    var discardTop: Int?
    var discard: [Int]?
    var players: [PlayerView]
    var pending: Pending?
    var discardNeed: Int?
    var result: GameResult?
    var stake: Int?
    var cube: Int?
    var pot: Int?
    var takeover: TakeoverInfo?
    var rules: RulesInfo?

    var isOver: Bool { phase == "gameOver" }
    var setsToWin: Int { rules?.setsToWin ?? 3 }
}

struct Turn: Decodable, Equatable {
    var player: Int
    var number: Int
    var plays: Int
    var max: Int
    var bonus: Int?
    var gambled: Bool?
    var lapsed: Int?
    var mech: String?
    var playsLeft: Int
}

struct PlayerView: Decodable, Equatable, Identifiable {
    var index: Int
    var name: String
    var handCount: Int
    var hand: [Int]?
    var bank: [Int]
    var bankTotal: Int
    var sets: [PropSet]
    var loose: [Int]?
    var fullColors: [String]
    var tableValue: Int?
    var awards: [String]?
    var boost: Boost?
    var gift: Int?
    var power: Int?
    var surge: Surge?
    var stats: PlayerStats?

    var id: Int { index }
    /// 有几种颜色凑齐了整套（同色两套只算一种）
    var fullCount: Int { fullColors.count }
}

/// 一局的数据（结束页的表）
struct PlayerStats: Decodable, Equatable {
    var cardsPlayed: Int?
    var received: Int?
    var paid: Int?
    var biggestHit: Int?
    var steals: Int?
    var setsStolen: Int?
    var justSayNo: Int?
    var bets: Int?
    var betsWon: Int?
}

struct PropSet: Decodable, Equatable, Identifiable {
    var id: Int
    var color: String
    var cards: [Int]
    var house: Int?
    var hotel: Int?
    var size: Int
    var full: Bool
    var rent: Int
    var mortgage: Mortgage?
}

struct Mortgage: Decodable, Equatable {
    var turn: Int
    var cost: Int
    var cheapAt: Int?
}

struct Boost: Decodable, Equatable {
    var mult: Int
    var colors: [String]
}

struct Surge: Decodable, Equatable {
    var left: Int
    var since: Int?
}

struct Pending: Decodable, Equatable {
    var id: Int
    var action: String
    var actor: Int?
    var target: Int?
    var cardId: Int?
    var amount: Int?
    var color: String?
    var awaiting: Int?
    var targetCardId: Int?
    var giveCardId: Int?
    var targetSetId: Int?
    var bet: Int?
    var doubles: [Int]?
    var chain: [ChainLink]?
}

struct ChainLink: Decodable, Equatable {
    var player: Int
    var cardId: Int?
}

struct GameResult: Decodable, Equatable {
    var winner: Int?
    var reason: String?
    var turn: Int?
    var stake: Int?
}

struct TakeoverInfo: Decodable, Equatable {
    var color: String?
    var player: Int?
}

struct RulesInfo: Decodable, Equatable {
    var setsToWin: Int?
    var handLimit: Int?
    var playsPerTurn: Int?
    /// 赌一把（倍率押注）开着没有
    var gamble: Bool?
}

// MARK: - 能做什么

struct Options: Decodable, Equatable {
    var player: Int
    var phase: String
    var yourTurn: Bool
    var playsLeft: Int
    var canEndTurn: Bool
    var canResign: Bool
    var hand: [HandOption]
    var moves: Moves?
    var raise: RaiseOption?
    var redeem: [RedeemOption]?
    var respond: Respond?
    var discard: DiscardOption?

    func hand(_ cardId: Int) -> HandOption? { hand.first { $0.cardId == cardId } }
}

struct HandOption: Decodable, Equatable, Identifiable {
    var cardId: Int
    var bank: Bool
    var play: PlayOption?

    var id: Int { cardId }
}

/// 一张手牌能怎么打（kind：property / rent / passGo / debtCollector / birthday / house / hotel / slyDeal / forcedDeal /
/// dealBreaker / bankruptcy / liquidation / hugeWin）
struct PlayOption: Decodable, Equatable {
    var kind: String
    var colors: [PlayColor]?
    var doubleIds: [Int]?
    var maxDoubles: Int?
    var wild: Bool?
    var bets: [Int]?
    var half: Bool?
    var amount: Int?
    var setIds: [Int]?
    var targets: [Int]?
    var give: [Int]?
    var take: [Int]?
    var count: Int?
    var handCount: Int?
    var remove: Int?
    var mult: Int?
}

/// 地产能放的颜色（{color, setIds}）、租金能收的颜色（{color, amount, base, boost, surge}）；
/// 「Huge Win」的 colors 是纯颜色名，也解成这个
struct PlayColor: Decodable, Equatable {
    var color: String
    var setIds: [Int]?
    var amount: Int?
    var base: Int?
    var boost: Int?
    var surge: Int?

    private enum Keys: String, CodingKey { case color, setIds, amount, base, boost, surge }

    init(from decoder: Decoder) throws {
        if let s = try? decoder.singleValueContainer().decode(String.self) {
            color = s
            return
        }
        let c = try decoder.container(keyedBy: Keys.self)
        color = try c.decode(String.self, forKey: .color)
        setIds = try c.decodeIfPresent([Int].self, forKey: .setIds)
        amount = try c.decodeIfPresent(Int.self, forKey: .amount)
        base = try c.decodeIfPresent(Int.self, forKey: .base)
        boost = try c.decodeIfPresent(Int.self, forKey: .boost)
        surge = try c.decodeIfPresent(Int.self, forKey: .surge)
    }
}

struct Moves: Decodable, Equatable {
    var cards: [MoveCard]
    var buildings: [MoveBuilding]
}

struct MoveCard: Decodable, Equatable {
    var cardId: Int
    var fromSetId: Int
    var color: String
    var targets: [MoveTarget]
}

struct MoveTarget: Decodable, Equatable {
    var color: String
    var setIds: [Int]
    var auto: Bool
}

struct MoveBuilding: Decodable, Equatable {
    var cardId: Int
    var fromSetId: Int?
    var setIds: [Int]
}

struct RaiseOption: Decodable, Equatable {
    var stake: Int
    var from: Int
}

struct RedeemOption: Decodable, Equatable {
    var setId: Int
    var color: String
    var cost: Int
    var early: Bool?
    var cheapAt: Int?
}

struct DiscardOption: Decodable, Equatable {
    var count: Int
}

/// 被针对 / 要回应时的选项（付款、接受、反对、弃权；秘密竞价、礼物、拍卖、轮盘赌、大亨各有自己的字段）
struct Respond: Decodable, Equatable {
    var pendingId: Int
    var action: String
    var role: String?
    var amount: Int?
    var jsnIds: [Int]?
    var canJustSayNo: Bool?
    var canAccept: Bool?
    var mustPay: Bool?
    var payable: [Int]?
    var payableTotal: Int?
    var mustPayAll: Bool?
    var suggested: [Int]?
    // 加注
    var canFold: Bool?
    var stake: Int?
    var from: Int?
    // 秘密竞价
    var color: String?
    var bank: [Int]?
    var bankTotal: Int?
    var oppBid: Bool?
    var mySetId: Int?
    var oppSetId: Int?
    // 礼物
    var canOpen: Bool?
    var canGive: Bool?
    // 拍卖
    var cardId: Int?
    var price: Int?
    var leader: Int?
    var min: Int?
    var max: Int?
    var canBid: Bool?
    // 恶意收购（轮盘赌）
    var chips: Int?
    var start: Int?
    var spins: Int?
    var maxSpins: Int?
    var canCashOut: Bool?
    var picks: [String]?
    var numbers: [Int]?
    var mult: Int?
    // 贪婪大亨
    var propValue: Int?
    var cash: Int?
    var pct: Int?
    var rentAny: Int?
    var step: Int?
}

// MARK: - 事件、聊天

/// 一次更新里发生的事（已按座位脱敏），type 见引擎的 emit
struct GameEvent: Equatable {
    let raw: JSONValue
    var type: String { raw["type"]?.string ?? "" }
    var player: Int? { raw["player"]?.int }
    var amount: Int? { raw["amount"]?.int }
    var cardId: Int? { raw["cardId"]?.int }
    var cardIds: [Int] { raw["cardIds"]?.array?.compactMap(\.int) ?? [] }
    var color: String? { raw["color"]?.string }
}

struct ChatMessage: Decodable, Equatable, Identifiable {
    var id: Int
    var seat: Int
    var text: String
    var at: Double?
}
