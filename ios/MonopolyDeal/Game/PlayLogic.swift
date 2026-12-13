import SwiftUI

/// 收益预期（网页端 gainOfPlay / bestGain）：一张收钱的牌最多能收多少
enum Gain {
    static func of(_ p: PlayOption) -> Int {
        func hv(_ x: Int) -> Int { p.half == true ? (x + 1) / 2 : x }
        switch p.kind {
        case "rent":
            let top = (p.colors ?? []).map { $0.amount ?? 0 }.max() ?? 0
            return hv(top * (1 << (p.maxDoubles ?? 0)))
        case "debtCollector", "birthday", "bankruptcy":
            return hv(p.amount ?? 0)
        default:
            return 0
        }
    }

    static func best(_ p: PlayOption) -> Int {
        of(p) * ((p.bets ?? []).max() ?? 1)
    }
}

/// 自动理牌（网页端 sortHand）：地产按颜色 → 多功能地产 → 租金 → 行动牌（越狠越靠前）→ 钱（大到小）
enum HandOrder {
    static let actionOrder = ["dealBreaker", "hugeWin", "liquidation", "bankruptcy", "justSayNo", "slyDeal", "forcedDeal",
                              "debtCollector", "birthday", "doubleRent", "house", "hotel", "passGo"]

    static func sorted(_ ids: [Int]) -> [Int] {
        let m = Meta.current
        func ci(_ k: String?) -> Int { k.flatMap { m.colorKeys.firstIndex(of: $0) } ?? 0 }
        func key(_ id: Int) -> (Int, Int, Int) {
            guard let c = m.card(id) else { return (9, 0, id) }
            switch c.type {
            case "property": return (0, ci(c.color), id)
            case "wild": return (1, c.any == true ? 99 : ci(c.colors?.first), id)
            case "rent": return (2, c.any == true ? 99 : ci(c.colors?.first), id)
            case "action": return (3, actionOrder.firstIndex(of: c.action ?? "") ?? 50, id)
            default: return (4, -c.value, id)
            }
        }
        return ids.sorted { key($0) < key($1) }
    }
}

// MARK: - 主按钮

/// 主按钮现在是什么（网页端 mainButton）
@MainActor
enum MainButton {
    struct Spec {
        let label: String
        var kind: WebButtonStyle.Kind = .primary
        var disabled = false
        var action: () -> Void = {}
    }

    static func state(_ s: GameSession, table: TableState) -> Spec {
        guard let v = s.view, let o = s.options else { return Spec(label: "正在连接", kind: .plain, disabled: true) }
        let opp = s.playerName(s.opponent)
        if !s.demo && s.net != .open {
            return Spec(label: s.net == .offline ? "网络断开了" : "正在重新连接", kind: .plain, disabled: true)
        }
        if v.isOver {
            let want = s.info?.rematch ?? [false, false]
            if want[safe: s.me] == true {
                return Spec(label: s.info?.player(s.opponent)?.online == false ? "等 \(opp) 上线" : "等 \(opp) 确认", disabled: true)
            }
            return Spec(label: want[safe: s.opponent] == true ? "\(opp) 想再来一局" : "再来一局") { s.rematch() }
        }
        if let pd = v.pending, v.phase == "respond", pd.action == "takeover" {
            return Spec(label: pd.awaiting == s.me ? "轮盘赌：轮到你" : "看轮盘赌", kind: .gold) { table.answerHidden = false }
        }
        if let pd = v.pending, v.phase == "respond", pd.action == "sale" {
            return Spec(label: "拍卖 · \(o.respond == nil ? "你领先" : money(pd.amount ?? 0))", kind: .gold) { table.answerHidden = false }
        }
        if let r = o.respond {
            let label: String
            switch r.action {
            case "auction": label = "出价"
            case "gift": label = "打开礼盒"
            case "tycoon": label = "贪婪大亨"
            default: label = "回应"
            }
            return Spec(label: label, kind: ["auction", "gift", "tycoon"].contains(r.action) ? .gold : .alert) { table.answerHidden = false }
        }
        if let d = o.discard {
            return Spec(label: "弃掉 \(d.count) 张", kind: .alert) { table.answerHidden = false }
        }
        if o.canEndTurn {
            return Spec(label: "结束回合") { PlayFlow.send(.endTurn, session: s, table: table) }
        }
        if let p = s.info?.player(s.opponent), !p.online {
            let need = (s.info?.claimAfter ?? 300_000) / 1000
            let away = (p.away ?? 0) / 1000
            if away >= need {
                return Spec(label: "对方离线 · 判我获胜", kind: .gold) { s.claimWin() }
            }
            let left = Int(need - away)
            return Spec(label: "对方离线 · \(left / 60):\(String(format: "%02d", left % 60)) 后可判胜", kind: .plain, disabled: true)
        }
        return Spec(label: v.phase == "respond" ? "等对方回应" : "对方回合", kind: .plain, disabled: true)
    }
}

// MARK: - 出牌流程

/// 打出去：能一步打出去的直接发；要选颜色、目标、翻倍、赌一把的打开出牌面板
@MainActor
enum PlayFlow {
    static func send(_ a: GameAction, session: GameSession, table: TableState) {
        Task {
            if await session.act(a) {
                Haptics.thump()
                table.close()
            }
        }
    }

    static func canPlay(_ h: HandOption, options: Options) -> Bool {
        guard options.playsLeft > 0, options.canEndTurn else { return false }
        if Meta.current.card(h.cardId)?.isMoney == true { return h.bank }
        return h.play != nil
    }

    /// 面板上主按钮的字（网页端：打出地产、收租 6M……）
    static func label(_ h: HandOption, options: Options) -> String {
        guard let c = Meta.current.card(h.cardId) else { return "打出" }
        if c.isMoney { return "存进银行" }
        guard let p = h.play else { return "打出" }
        switch p.kind {
        case "property": return "打出地产"
        case "rent": return "收租"
        case "passGo": return "打出 · 摸 2 张"
        case "debtCollector": return "讨债 \(p.amount ?? 5)M"
        case "birthday": return "过生日 · 每人 \(p.amount ?? 2)M"
        case "house": return "盖房屋"
        case "hotel": return "盖旅馆"
        case "slyDeal": return "选一张拿走"
        case "forcedDeal": return "选两张交换"
        case "dealBreaker": return "抢一整套"
        case "bankruptcy": return "破产 · 拿走 \(p.amount ?? 0)M"
        case "liquidation": return "清算一整套"
        case "hugeWin": return "打出 Huge Win"
        default: return "打出"
        }
    }

    static func play(_ id: Int, session: GameSession, table: TableState) {
        guard let o = session.options, let h = o.hand(id), let c = Meta.current.card(id) else { return }
        if c.isMoney { send(.bank(id), session: session, table: table); return }
        guard let p = h.play else { return }
        let bets = p.bets ?? []
        switch p.kind {
        case "property":
            let cols = p.colors ?? []
            if cols.count == 1, (cols[0].setIds?.count ?? 0) <= 1 {
                send(.property(id, color: cols[0].color, setId: cols[0].setIds?.first), session: session, table: table)
            } else {
                table.open(.play(id))
            }
        case "passGo", "hugeWin", "bankruptcy":
            send(.action(id), session: session, table: table)
        case "debtCollector", "birthday":
            if bets.isEmpty { send(.action(id), session: session, table: table) } else { table.open(.play(id)) }
        case "house", "hotel":
            if let ids = p.setIds, ids.count == 1 {
                send(GameAction(type: "PLAY_ACTION", cardId: id, setId: ids[0]), session: session, table: table)
            } else {
                table.open(.play(id))
            }
        case "rent":
            let cols = p.colors ?? []
            if cols.count == 1, (p.maxDoubles ?? 0) == 0, bets.isEmpty {
                send(GameAction(type: "PLAY_ACTION", cardId: id, color: cols[0].color), session: session, table: table)
            } else {
                table.open(.play(id))
            }
        default:
            table.open(.play(id))
        }
    }
}
