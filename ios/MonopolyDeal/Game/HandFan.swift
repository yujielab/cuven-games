import SwiftUI

// MARK: - 扇形手牌

/// 手牌（网页端 handHTML + layoutHand）：像握在手里一样，所有牌绕下方同一个圆心排成一段圆弧——越往两边转得越多、也沉得越低。
/// 最外侧那张转 A 度：2 张 ±6°，之后每多一张 +5.5°，最多 ±22°；扇形左右铺满，最外那张最多伸出两成；放不下先收小扇形
struct HandFan: View {
    let session: GameSession
    let table: TableState
    let width: CGFloat
    let cardWidth: CGFloat

    var body: some View {
        let hand = HandOrder.sorted(session.view?.players[safe: session.me]?.hand ?? [])
        let hw = cardWidth
        let hh = hw / Theme.cardRatio
        let pad = 8 + hw * 0.26
        let fan = Fan.layout(n: hand.count, hw: hw, hh: hh, cw: width - 28, pad: pad)
        let selected: Int? = { if case .card(let id) = table.sheet { return id }; return nil }()
        ZStack(alignment: .topLeading) {
            ForEach(Array(hand.enumerated()), id: \.element) { k, id in
                let a = fan.angle(k)
                let sel = selected == id
                CardView(cardId: id, width: hw)
                    .overlay(alignment: .topLeading) { gainBadge(id, hw: hw) }
                    .opacity(muted(id) ? 0.55 : 1)
                    .scaleEffect(sel ? 1.03 : 1, anchor: .bottom)
                    .rotationEffect(.degrees(sel ? 0 : a), anchor: .bottom)
                    .shadow(color: sel ? Theme.ink.opacity(0.18) : .clear, radius: 14, y: 14)
                    .offset(x: 14 + fan.left + CGFloat(k) * fan.step, y: 26 + (sel ? fan.y(k) - 18 : fan.y(k)))
                    .zIndex(sel ? 100 : Double(k))
                    .onTapGesture {
                        Haptics.select()
                        if sel { table.close() } else { table.open(.card(id)) }
                    }
                    .transition(.asymmetric(insertion: .offset(y: 60).combined(with: .opacity), removal: .scale(scale: 0.5).combined(with: .opacity)))
                    .accessibilityLabel(label(id))
                    .accessibilityAddTraits(.isButton)
            }
        }
        .frame(width: width, height: hh + 26 + pad, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            HandCountChip(count: hand.count, over: hand.count > (session.view?.rules?.handLimit ?? 7))
                .padding(.trailing, 14)
                .padding(.top, 2)
        }
        .overlay(alignment: .top) {
            SpeechBubble(session: session, seat: session.me).offset(y: -24)
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: hand)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("我的手牌 \(hand.count) 张")
    }

    /// 自己回合里打不出、也存不进银行的牌：淡一点
    private func muted(_ id: Int) -> Bool {
        guard let o = session.options, o.canEndTurn, o.playsLeft > 0, let h = o.hand(id) else { return false }
        return h.play == nil && !h.bank
    }

    /// 收钱的牌：左上角写最多能收多少（网页端 .gain）
    @ViewBuilder
    private func gainBadge(_ id: Int, hw: CGFloat) -> some View {
        if let o = session.options, o.canEndTurn, o.playsLeft > 0, let p = o.hand(id)?.play {
            let g = Gain.best(p)
            if g > 0 {
                Text("\((p.bets ?? []).isEmpty ? "收" : "最高") \(g)M")
                    .font(.num(11, .heavy))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(Capsule().fill(Theme.goldFace))
                    .offset(x: hw * 0.05, y: -6)
            }
        }
    }

    private func label(_ id: Int) -> String {
        guard let c = Meta.current.card(id) else { return "" }
        var t = c.zh
        if !c.isMoney && c.value > 0 { t += "，\(c.value)M" }
        if muted(id) { t += "，现在打不出" }
        return t
    }
}

/// 扇形的几何（网页端 fanFor）
struct Fan {
    var step: CGFloat = 0
    var th: Double = 0        // 相邻两张夹角（度）
    var R: CGFloat = 0
    var k: CGFloat = 1        // 竖直方向压扁
    var left: CGFloat = 0     // 第一张的左边
    var n = 0

    func angle(_ i: Int) -> Double { n > 1 ? (Double(i) - Double(n - 1) / 2) * th : 0 }

    func y(_ i: Int) -> CGFloat {
        let a = angle(i) * .pi / 180
        return R * (1 - CGFloat(cos(a))) * k
    }

    static func layout(n: Int, hw: CGFloat, hh: CGFloat, cw: CGFloat, pad: CGFloat) -> Fan {
        guard n > 1 else { return Fan(step: 0, th: 0, R: 0, k: 1, left: (cw - hw) / 2, n: n) }
        let rad = Double.pi / 180
        func swing(_ A: Double) -> CGFloat { hh * CGFloat(sin(A * rad)) - hw / 2 * CGFloat(1 - cos(A * rad)) }
        var A = min(22, max(6, 5.5 * Double(n - 1)))
        while A >= 6 {
            let room = cw + 2 * 0.2 * hw - 2 * swing(A)
            let step = min(hw + 8, (room - hw) / CGFloat(n - 1))
            let corner = hw / 2 * CGFloat(sin(A * rad))
            if step >= 34 && corner <= pad - 6 {
                let th = 2 * A / Double(n - 1)
                let R = step / CGFloat(th * rad)
                let dip = R * CGFloat(1 - cos(A * rad))
                let wide = hw + CGFloat(n - 1) * step
                return Fan(step: step, th: th, R: R, k: min(1, (pad - 2 - corner) / max(dip, 0.1)), left: (cw - wide) / 2, n: n)
            }
            A -= 1
        }
        // 收到 ±6° 还放不下：叠起来，每张露出一窄条
        let step = max(18, min(44, (cw - hw) / CGFloat(n - 1)))
        let wide = hw + CGFloat(n - 1) * step
        return Fan(step: step, th: 0, R: 0, k: 1, left: (cw - wide) / 2, n: n)
    }
}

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

/// 底部（网页端 .dock）：一个大主按钮；能加注时，按钮正上方骑一枚金色胶囊
struct Dock: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        let b = MainButton.state(session, table: table)
        Button {
            Haptics.tap()
            b.action()
        } label: {
            HStack(spacing: 8) {
                if session.busy && session.net == .open { ProgressView().tint(b.kind == .plain ? Theme.ink : .white) }
                Text(b.label)
            }
        }
        .buttonStyle(.web(b.kind))
        .disabled(b.disabled)
        .overlay(alignment: .top) {
            if let r = session.options?.raise, session.options?.canEndTurn == true {
                Button {
                    PlayFlow.send(.raise, session: session, table: table)
                } label: {
                    Text("×\(r.stake)")
                        .font(.num(17, .heavy))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.goldFace))
                        .overlay(Capsule().strokeBorder(Theme.paper, lineWidth: 2))
                        .shadow(color: Theme.ink.opacity(0.18), radius: 8, y: 6)
                }
                .buttonStyle(.plain)
                .offset(y: -22)
                .accessibilityLabel("加注到 ×\(r.stake)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }
}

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
