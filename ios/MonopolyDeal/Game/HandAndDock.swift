import SwiftUI

// MARK: - 手牌

/// 手牌一排（v12：88 宽、错开 56，选中的抬高 22、描金边）。牌多了自动挤紧
struct HandRow: View {
    let session: GameSession
    let table: TableState
    let cardWidth: CGFloat

    var body: some View {
        let hand = HandOrder.sorted(session.view?.players[safe: session.me]?.hand ?? [])
        GeometryReader { g in
            let n = hand.count
            let w = cardWidth
            let avail = g.size.width - 20
            let step = n > 1 ? min(w * 0.66, (avail - w) / CGFloat(n - 1)) : 0
            let total = w + step * CGFloat(max(n - 1, 0))
            let x0 = (g.size.width - total) / 2
            ZStack(alignment: .topLeading) {
                ForEach(Array(hand.enumerated()), id: \.element) { i, id in
                    let selected = table.selected == id
                    CardView(cardId: id, width: w)
                        .overlay {
                            if selected {
                                RoundedRectangle(cornerRadius: w * 0.075, style: .continuous)
                                    .strokeBorder(Theme.gold, lineWidth: 3)
                                    .shadow(color: Theme.gold, radius: 8)
                            }
                        }
                        .saturation(usable(id) ? 1 : 0.35)
                        .brightness(usable(id) ? 0 : -0.12)
                        .offset(x: x0 + CGFloat(i) * step, y: selected ? 0 : 22)
                        .zIndex(selected ? 100 : Double(i))
                        .onTapGesture { table.select(id) }
                        .onLongPressGesture(minimumDuration: 0.35) {
                            Haptics.thump()
                            table.detail = id
                        }
                        .transition(.asymmetric(insertion: .offset(y: 60).combined(with: .opacity),
                                                removal: .scale(scale: 0.5).combined(with: .opacity)))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityAction(named: "放大看") { table.detail = id }
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: hand)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: table.selected)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("我的手牌 \(hand.count) 张")
    }

    /// 轮到我出牌时，用不了的牌（存不了银行、也打不出去）灰一点
    private func usable(_ id: Int) -> Bool {
        guard session.myTurn, let h = session.options?.hand(id) else { return true }
        return h.bank || h.play != nil || Meta.current.card(id)?.isProperty == true && session.options?.playsLeft ?? 0 > 0
    }
}

/// 自动理牌：地产（按颜色）→ 多功能地产 → 租金 → 行动 → 钱
enum HandOrder {
    static func sorted(_ ids: [Int]) -> [Int] {
        let m = Meta.current
        func rank(_ id: Int) -> (Int, Int, Int) {
            guard let c = m.card(id) else { return (9, 0, id) }
            let colorIndex = c.propertyColors.first.flatMap { m.colorKeys.firstIndex(of: $0) } ?? 0
            switch c.type {
            case "property": return (0, colorIndex, id)
            case "wild": return (1, c.any == true ? 99 : colorIndex, id)
            case "rent": return (2, c.any == true ? 99 : colorIndex, id)
            case "action": return (3, -c.value, id)
            default: return (4, -c.value, id)
            }
        }
        return ids.sorted { rank($0) < rank($1) }
    }
}

// MARK: - 操作条

/// 底部操作条：[存银行] [主操作] [结束]；不是自己出牌时显示在等谁
struct Dock: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        let o = session.options
        Group {
            if let o, o.canEndTurn, session.view?.phase == "play" {
                myTurn(o)
            } else {
                waiting
            }
        }
        .frame(height: 60)
        .disabled(session.busy)
    }

    @ViewBuilder
    private func myTurn(_ o: Options) -> some View {
        let sel = table.selected.flatMap { o.hand($0) }
        let card = sel.flatMap { Meta.current.card($0.cardId) }
        HStack(spacing: 10) {
            if let sel, card?.isMoney == false {
                Button("存银行") { PlayFlow.bank(sel.cardId, session: session, table: table) }
                    .buttonStyle(.chunky(.secondary, height: 54))
                    .frame(width: 92)
                    .disabled(!sel.bank)
            }
            Button {
                if let sel { PlayFlow.play(sel.cardId, session: session, table: table) } else { PlayFlow.endTurn(session: session, table: table) }
            } label: {
                HStack(spacing: 6) {
                    if session.busy { ProgressView().tint(Theme.navy) }
                    Text(PlayFlow.mainLabel(sel, options: o))
                }
            }
            .buttonStyle(.chunky(.primary, height: 54))
            .disabled(sel != nil && !PlayFlow.canPlay(sel!, options: o))
            if sel != nil || o.playsLeft > 0 {
                Button("结束") { PlayFlow.endTurn(session: session, table: table) }
                    .buttonStyle(.chunky(.secondary, height: 54))
                    .frame(width: 76)
            }
        }
    }

    private var waiting: some View {
        HStack(spacing: 10) {
            if let v = session.view {
                if v.isOver {
                    Text("对局结束").font(.ui(15, .black))
                } else {
                    WaitingDots()
                    Text(waitingText(v)).font(.ui(15, .black)).lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.1)))
    }

    private func waitingText(_ v: GameView) -> String {
        let me = session.me
        if v.phase == "respond", let a = v.pending?.awaiting {
            return a == me ? "轮到你回应" : "等 \(session.playerName(a)) 回应…"
        }
        if v.phase == "discard" { return v.turn.player == me ? "先弃牌" : "\(session.playerName(v.turn.player)) 在弃牌…" }
        return v.turn.player == me ? "稍等…" : "等 \(session.playerName(v.turn.player)) 出牌…"
    }
}

// MARK: - 出牌流程

/// 点「主操作」以后：能一步打出去的直接发；要选颜色、目标、翻倍、赌一把的打开面板
@MainActor
enum PlayFlow {
    static func send(_ a: GameAction, session: GameSession, table: TableState) {
        Task {
            let ok = await session.act(a)
            if ok {
                Haptics.thump()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    table.selected = nil
                    table.panel = nil
                }
            }
        }
    }

    static func bank(_ id: Int, session: GameSession, table: TableState) {
        send(.bank(id), session: session, table: table)
    }

    static func endTurn(session: GameSession, table: TableState) {
        send(.endTurn, session: session, table: table)
    }

    static func canPlay(_ h: HandOption, options: Options) -> Bool {
        guard options.playsLeft > 0 else { return false }
        if Meta.current.card(h.cardId)?.isMoney == true { return h.bank }
        return h.play != nil
    }

    static func mainLabel(_ h: HandOption?, options: Options) -> String {
        guard let h else { return options.playsLeft > 0 ? "结束回合" : "结束回合" }
        guard let c = Meta.current.card(h.cardId) else { return "打出" }
        if options.playsLeft == 0 { return "这回合出完了" }
        if c.isMoney { return "存银行 \(money(c.value))" }
        guard let p = h.play else {
            switch c.action {
            case "justSayNo": return "被针对时才能用"
            case "doubleRent": return "和租金卡一起用"
            default: return c.isProperty ? "放不下" : "现在用不了"
            }
        }
        switch p.kind {
        case "property": return "放到地产"
        case "rent":
            let top = (p.colors ?? []).map { $0.amount ?? 0 }.max() ?? 0
            return "收租 \(money(top))"
        case "passGo": return "经过 · 摸 2 张"
        case "debtCollector": return "讨债 \(money(p.amount ?? 5))"
        case "birthday": return "过生日 · 收 \(money(p.amount ?? 2))"
        case "house": return "盖房子"
        case "hotel": return "盖旅馆"
        case "slyDeal": return "选一张拿走"
        case "forcedDeal": return "选两张交换"
        case "dealBreaker": return "抢一整套"
        case "bankruptcy": return "破产 · 拿走 \(money(p.amount ?? 0))"
        case "liquidation": return "清算一整套"
        case "hugeWin": return "Huge Win"
        default: return "打出"
        }
    }

    static func play(_ id: Int, session: GameSession, table: TableState) {
        guard let o = session.options, let h = o.hand(id), let c = Meta.current.card(id) else { return }
        if c.isMoney { bank(id, session: session, table: table); return }
        guard let p = h.play else { return }
        let bets = p.bets ?? []
        switch p.kind {
        case "property":
            let cols = p.colors ?? []
            if cols.count == 1, (cols[0].setIds?.count ?? 0) <= 1 {
                send(.property(id, color: cols[0].color, setId: cols[0].setIds?.first), session: session, table: table)
            } else {
                table.panel = .play(id)
            }
        case "passGo", "hugeWin", "bankruptcy":
            send(.action(id), session: session, table: table)
        case "debtCollector", "birthday":
            if bets.isEmpty { send(.action(id), session: session, table: table) } else { table.panel = .play(id) }
        case "house", "hotel":
            if let ids = p.setIds, ids.count == 1 {
                send(GameAction(type: "PLAY_ACTION", cardId: id, setId: ids[0]), session: session, table: table)
            } else {
                table.panel = .play(id)
            }
        case "rent":
            let cols = p.colors ?? []
            if cols.count == 1, (p.maxDoubles ?? 0) == 0, bets.isEmpty {
                send(GameAction(type: "PLAY_ACTION", cardId: id, color: cols[0].color), session: session, table: table)
            } else {
                table.panel = .play(id)
            }
        default:
            table.panel = .play(id)
        }
    }
}
