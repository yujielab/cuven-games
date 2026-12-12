import Foundation
import DealCore

/// 发给服务器的动作（服务器只认这些字段，player 由服务器按座位填）
struct GameAction: Encodable, Equatable {
    var type: String
    var cardId: Int? = nil
    var color: String? = nil
    var setId: Int? = nil
    var doubles: [Int]? = nil
    var targetCardId: Int? = nil
    var giveCardId: Int? = nil
    var targetSetId: Int? = nil
    var cardIds: [Int]? = nil
    var bet: Int? = nil
    var give: Bool? = nil
    var vampire: Bool? = nil
    var pick: JSONValue? = nil   // 轮盘赌：red / black / odd / even 或一个数字
    var wager: Int? = nil
    var amount: Int? = nil

    // 常用的几种
    static func bank(_ id: Int) -> GameAction { GameAction(type: "PLAY_BANK", cardId: id) }
    static func property(_ id: Int, color: String, setId: Int? = nil) -> GameAction {
        GameAction(type: "PLAY_PROPERTY", cardId: id, color: color, setId: setId)
    }
    static func action(_ id: Int) -> GameAction { GameAction(type: "PLAY_ACTION", cardId: id) }
    static let endTurn = GameAction(type: "END_TURN")
    static let accept = GameAction(type: "ACCEPT")
    static let fold = GameAction(type: "FOLD")
    static let raise = GameAction(type: "RAISE")
    static let resign = GameAction(type: "RESIGN")
    static func pay(_ ids: [Int]) -> GameAction { GameAction(type: "PAY", cardIds: ids) }
    static func justSayNo(_ id: Int) -> GameAction { GameAction(type: "JUST_SAY_NO", cardId: id) }
    static func discard(_ ids: [Int]) -> GameAction { GameAction(type: "DISCARD", cardIds: ids) }

    /// 这几种是「回应」：答的是某个决定点，答完面板马上收起
    var isAnswer: Bool { ["PAY", "ACCEPT", "JUST_SAY_NO", "BID", "GIFT", "TYCOON", "DISCARD", "FOLD", "SALE_BID", "SPIN", "CASH_OUT"].contains(type) }
}
