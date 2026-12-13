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
        guard Profile.autoSort else { return ids }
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
        if table.target != nil {
            return Spec(label: "取消选择", kind: .plain) { PlayFlow.cancelTarget(table) }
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
        table.closeZone()
        // 网页端：出牌「唰」一声，存钱是金币，赌一把是筹码
        switch a.type {
        case "PLAY_BANK": SoundFX.shared.play("coin")
        case "PLAY_PROPERTY", "PLAY_ACTION", "MOVE_CARD": SoundFX.shared.play(a.bet != nil ? "chips" : "card")
        case "END_TURN": SoundFX.shared.play("swoosh")
        default: SoundFX.shared.play("tap")
        }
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

    /// 点一张手牌（网页端 DO.hand）：自己回合里能打出的收租卡弹出倍率弧；别的牌打开说明面板；再点一下放下
    static func tapHand(_ id: Int, session: GameSession, table: TableState) {
        Haptics.select()
        SoundFX.shared.play("tap")
        table.closeZone()
        if let t = table.target {
            // 选目标时点手牌：点同一张就取消，点别的就换成那张
            withAnimation(.easeOut(duration: 0.24)) { table.target = nil }
            if t.cardId == id { return }
        }
        if table.pick == id {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { table.pick = nil }
            return
        }
        if case .card(let cur) = table.sheet, cur == id { table.close(); return }
        let o = session.options
        if o?.canEndTurn == true, o?.hand(id)?.play != nil, Meta.current.card(id)?.type == "rent" {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                table.sheet = nil
                table.pick = id
            }
        } else {
            table.pick = nil
            table.open(.card(id))
        }
    }

    /// 倍率弧开着没有（网页端 pickOn）
    static func pickOn(_ s: GameSession, _ t: TableState) -> Bool {
        guard let id = t.pick, t.sheet == nil, s.options?.canEndTurn == true else { return false }
        return s.view?.players[safe: s.me]?.hand?.contains(id) == true
    }

    /// 倍率弧开着时顶栏说这张牌能得什么（网页端 pickHint）
    static func pickHint(_ id: Int, session: GameSession) -> String? {
        guard let c = Meta.current.card(id), let p = session.options?.hand(id)?.play else { return nil }
        let g = Gain.of(p)
        let upTo = p.kind == "rent" && ((p.maxDoubles ?? 0) > 0 || (p.colors ?? []).count > 1)
        let one = g > 0 ? "×1 \(upTo ? "最多" : "")收 \(g)M" : "×1 打出「\(c.zh)」"
        if let b = p.bets, let top = b.max() { return "\(one) · 押中最多 \(g * top)M，不中作废" }
        if let v = session.view, g > 0, v.rules?.gamble == true, v.turn.gambled == true || v.turn.mech != nil {
            return "\(one) · \(v.turn.gambled == true ? "本回合已赌过" : "这回合不能再赌")"
        }
        return one
    }

    /// 倍率弧上点了 ×m（网页端 pickPlay）：×1 直接打出，×2–×5 押这个倍数；还要选颜色 / 翻倍的打开面板（倍数先选好），要选目标的去选目标
    static func pickPlay(_ id: Int, _ m: Int, session: GameSession, table: TableState) {
        guard let p = session.options?.hand(id)?.play else { return }
        let bets = p.bets ?? []
        let bet: Int? = m > 1 && bets.contains(m) ? m : nil
        if m > 1 && bet == nil { return }
        func go(_ a: GameAction) {
            var a = a
            a.bet = bet
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { table.pick = nil }
            send(a, session: session, table: table)
        }
        func sheet() {
            table.pick = nil
            table.betPreset = bet ?? 0
            table.open(.card(id))
        }
        func target() {
            table.pick = nil
            startTarget(id, session: session, table: table)
        }
        let cols = p.colors ?? []
        switch p.kind {
        case "property":
            if cols.count == 1 { go(.property(id, color: cols[0].color)) } else { sheet() }
        case "passGo", "bankruptcy", "hugeWin", "debtCollector", "birthday":
            go(.action(id))
        case "house", "hotel":
            if let ids = p.setIds, ids.count == 1 { go(GameAction(type: "PLAY_ACTION", cardId: id, setId: ids[0])) } else { target() }
        case "rent":
            let boostLost = session.view?.players[safe: session.me]?.boost != nil && !cols.contains { ($0.boost ?? 0) > 1 }
            if cols.count == 1, (p.maxDoubles ?? 0) == 0, !boostLost { go(GameAction(type: "PLAY_ACTION", cardId: id, color: cols[0].color)) } else { sheet() }
        default:
            target()
        }
    }

    /// 进入在桌上选目标（网页端 startTarget）
    static func startTarget(_ id: Int, session: GameSession, table: TableState) {
        guard let p = session.options?.hand(id)?.play else { return }
        let me = session.me, opp = session.opponent
        let t: TargetMode
        switch p.kind {
        case "slyDeal":
            t = TargetMode(cardId: id, kind: p.kind, bySet: false, owner: opp, valid: Set(p.targets ?? []), prompt: "选一张要拿走的地产")
        case "forcedDeal":
            t = TargetMode(cardId: id, kind: p.kind, bySet: false, owner: me, valid: Set(p.give ?? []), step: "give", take: p.take ?? [], prompt: "先选你要交出的地产")
        case "dealBreaker":
            t = TargetMode(cardId: id, kind: p.kind, bySet: true, owner: opp, valid: Set(p.targets ?? []), prompt: "选要抢的整套")
        case "liquidation":
            t = TargetMode(cardId: id, kind: p.kind, bySet: true, owner: opp, valid: Set(p.targets ?? []), prompt: "选要清算的整套")
        case "house", "hotel":
            t = TargetMode(cardId: id, kind: p.kind, bySet: true, owner: me, valid: Set(p.setIds ?? []), prompt: "选要放\(p.kind == "house" ? "房屋" : "旅馆")的一套")
        default:
            return
        }
        withAnimation(.easeOut(duration: 0.24)) {
            table.pick = nil
            table.sheet = nil
            table.target = t
            // 能选的那组转到正对中线（滑过的作废）
            table.scroll[t.owner == me ? "me" : "opp"] = nil
        }
        Haptics.tap()
    }

    static func cancelTarget(_ table: TableState) {
        withAnimation(.easeOut(duration: 0.24)) { table.target = nil }
    }

    /// 在桌上点了一组 / 一张（网页端 pickTarget）：强买强卖先选自己的再选对方的；选好就打出
    @discardableResult
    static func pickTarget(bySet: Bool, id: Int, owner: Int, session: GameSession, table: TableState) -> Bool {
        guard var t = table.target, t.owner == owner, t.bySet == bySet, t.valid.contains(id) else { return false }
        if t.kind == "forcedDeal" && t.step == "give" {
            t.step = "take"
            t.give = id
            t.owner = session.opponent
            t.valid = Set(t.take)
            t.prompt = "用「\(Meta.current.card(id)?.zh ?? "")」换：再选对方的地产"
            withAnimation(.easeOut(duration: 0.24)) {
                table.target = t
                table.scroll["opp"] = nil
            }
            Haptics.select()
            return true
        }
        var a = GameAction(type: "PLAY_ACTION", cardId: t.cardId)
        switch t.kind {
        case "slyDeal": a.targetCardId = id
        case "forcedDeal": a.giveCardId = t.give; a.targetCardId = id
        case "dealBreaker", "liquidation": a.targetSetId = id
        default: a.setId = id
        }
        withAnimation(.easeOut(duration: 0.24)) { table.target = nil }
        send(a, session: session, table: table)
        return true
    }

    /// 选目标时点了桌上的一组（网页端 DO.set）
    static func tapSet(_ s: PropSet?, loose: Bool, seat: Int, session: GameSession, table: TableState) {
        guard let t = table.target else { return }
        if t.bySet {
            if let s { pickTarget(bySet: true, id: s.id, owner: seat, session: session, table: table) }
            return
        }
        // 换牌第二步点回自己这边：重选要交出的牌
        if t.kind == "forcedDeal", t.step == "take", seat == session.me {
            startTarget(t.cardId, session: session, table: table)
            tapSet(s, loose: loose, seat: seat, session: session, table: table)
            return
        }
        guard let s, !loose, t.owner == seat else { return }
        let valid = s.cards.filter { t.valid.contains($0) }
        if valid.count == 1 {
            pickTarget(bySet: false, id: valid[0], owner: seat, session: session, table: table)
        } else if valid.count > 1 {
            table.open(.setPick(seat: seat, setId: s.id))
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
                startTarget(id, session: session, table: table)
            }
        case "slyDeal", "forcedDeal", "dealBreaker", "liquidation":
            startTarget(id, session: session, table: table)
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
