import SwiftUI
import DealCore

// 一次更新带来的事件 → 声音、印章（网页端 playEvents / stamp）：牌落桌、收钱的金币声、「反对行动！」那种砸下来的大字、
// 轮到自己的提示音、赢 / 输的收尾

/// 砸在屏幕正中的大字（网页端 .stamp）：吃亏是酒红，对自己有利是祖母绿，大奖是金色
struct StampInfo: Equatable, Identifiable {
    enum Tone { case red, good, gold }
    let id = UUID()
    let text: String
    let tone: Tone
}

@MainActor
enum TableFX {
    static func run(_ b: GameSession.Batch, old: GameView?, session: GameSession, table: TableState) {
        guard !b.quiet, let v = session.view else { return }
        let me = session.me, opp = session.opponent
        let sfx = SoundFX.shared
        var t = 0.0
        func at() -> Double { t += 0.06; return t - 0.06 }
        var stamped = false
        func stamp(_ text: String, _ tone: StampInfo.Tone, depth: Int = 1) {
            guard !stamped else { return }
            stamped = true
            withAnimation(.spring(response: 0.22, dampingFraction: 0.6)) { table.stamp = StampInfo(text: text, tone: tone) }
            sfx.play("stamp", delay: 0.08, arg: Double(max(0, depth - 1)))
            if tone != .red { sfx.play("double", delay: 0.15) } else { sfx.play("sour", delay: 0.13) }
            if tone == .red { Haptics.warning() } else { Haptics.success() }
        }
        if b.newRound { sfx.play("riffle") }
        for e in b.events {
            let r = e.raw
            switch e.type {
            case "draw":
                if e.player == me, let n = r["count"]?.int, n > 0 {
                    for k in 0..<min(n, 5) { sfx.play("card", delay: at() + Double(k) * 0.03) }
                }
            case "property", "steal", "swap":
                sfx.play("card", delay: at())
                if e.type == "property", e.player == me, let sid = r["setId"]?.int,
                   let p = v.players[safe: me], let s = p.sets.first(where: { $0.id == sid }), !s.full {
                    let base = [523.25, 659.25, 783.99, 987.77][max(0, min(3, s.cards.count - 1))]
                    sfx.play("pluck", delay: 0.42, arg: base * pow(2, Double(p.fullColors.count) * 2 / 12))
                }
            case "bank":
                if e.player == opp { sfx.play("card", delay: at()) } else { sfx.play("coin", delay: 0.3, arg: 0.55) }
            case "building":
                sfx.play("set", delay: at())
            case "actionPlayed":
                if e.player == opp, r["target"]?.int == me { sfx.play("alert", delay: at()) } else { sfx.play("card", delay: at()) }
                // 对方打出的牌：在正中亮一下相，顶栏在这回合里一直写着他刚打了什么（网页端 revealCard / S.lastOpp）
                if e.player == opp, let cid = e.cardId {
                    let text = revealText(r, session: session)
                    table.lastOpp = LastOpp(turn: v.turn.number, text: text)
                    StageText.lastOpp = table.lastOpp
                    withAnimation(.easeOut(duration: 0.2)) { table.reveal = RevealInfo(cardId: cid, text: text, hit: r["target"]?.int == me) }
                    sfx.play("swoosh")
                    sfx.play("swoosh", delay: 1.1)
                }
            case "payment":
                let amt = r["paid"]?.int ?? e.amount ?? 0
                if r["from"]?.int != r["to"]?.int, amt > 0 {
                    let n = min(6, max(1, amt))
                    for k in 0..<n { sfx.play("clink", delay: 0.12 + Double(k) * 0.08, arg: Double(k)) }
                    sfx.play("coin", delay: 0.12 + Double(n) * 0.08 + 0.05)
                }
            case "justSayNo":
                stamp("反对行动！", e.player == me ? .good : .red, depth: r["depth"]?.int ?? 1)
            case "setStolen":
                stamp(r["to"]?.int == me ? "抢到一整套！" : "整套被抢走了", r["to"]?.int == me ? .good : .red)
            case "canceled":
                sfx.play("pop", delay: at())
            case "bankrupt":
                stamp(r["to"]?.int == me ? "破产！" : "银行被搬空", r["to"]?.int == me ? .good : .red)
            case "liquidated":
                stamp("清算！", r["by"]?.int == me ? .good : .red)
            case "hugeWin":
                stamp("HUGE WIN", r["by"]?.int == me ? .gold : .red)
            case "gamble":
                // 赌一把：老虎机（声音、结果都在 SlotView 里按转轮停下的时刻放）
                let mine = e.player == me
                let won = r["won"]?.bool == true
                let mult = r["mult"]?.int ?? 2
                let jp = r["jackpot"]?.int ?? 0
                let base = r["base"]?.int ?? 0
                let amount = r["amount"]?.int ?? 0
                let doubled = !(r["doubles"]?.array ?? []).isEmpty
                let nm = session.playerName(e.player ?? opp)
                let result = won ? "赢了！\(base)M → \(amount)M\(jp > 0 ? " · 奖池 +\(jp) 张" : "")" : "没中，这张牌\(doubled ? "和租金翻倍" : "")作废"
                table.slot = SlotInfo(title: mine ? "赌一把 · 押 ×\(mult)" : "\(nm) 押 ×\(mult)", result: result, won: won,
                                      plan: SlotPlan.gamble(won: won, mult: mult, jackpot: jp > 0), mine: mine, big: mult >= 4 || jp > 0, jackpot: jp > 0)
            case "turnStart":
                if e.player == me { sfx.play("turn", delay: 0.2); Haptics.tap() }
            case "gameOver":
                let w = v.result?.winner
                if w == me { sfx.play("victory", delay: 0.3) } else if w != nil { sfx.play("defeat", delay: 0.3) } else { sfx.play("bust", delay: 0.3) }
            default:
                break
            }
        }
        // 自己刚凑齐一套：和弦（第几套就往上移调）
        if let o = old?.players[safe: me], let p = v.players[safe: me], p.fullColors.count > o.fullColors.count, !v.isOver {
            sfx.play("set", delay: 0.08, arg: Double(p.fullColors.count))
            Haptics.success()
        }
    }
}

extension TableFX {
    /// 网页端 revealText：一句话说清对方打了什么
    static func revealText(_ e: JSONValue, session: GameSession) -> String {
        let p = e["player"]?.int ?? session.opponent
        let who = p == session.me ? "你" : session.playerName(p)
        let action = e["action"]?.string ?? ""
        let m = Meta.current
        func an(_ k: String) -> String { "「\(m.actions[k]?.zh ?? k)」" }
        let amount = e["amount"]?.int ?? 0
        let bet = e["bet"]?.int ?? 0
        let betText = bet > 1 ? "（赌赢 ×\(bet)）" : ""
        switch action {
        case "rent":
            let d = e["doubles"]?.array?.count ?? 0
            let boost = e["boost"]?.int ?? 0
            return "\(who) 收租 \(amount)M\(d > 0 ? "（翻倍 ×\(1 << d)）" : "")\(boost > 1 ? "（\(m.actions["hugeWin"]?.zh ?? "Huge Win") ×\(boost)）" : "")\(betText)"
        case "debtCollector": return "\(who) 讨债 \(amount)M\(betText)"
        case "birthday": return "\(who) 过生日，随礼 \(amount)M\(betText)"
        case "passGo": return "\(who) 打出\(an("passGo"))，再摸 2 张"
        case "bankruptcy": return "\(who) 打出\(an("bankruptcy"))，要拿走全部银行 \(amount)M"
        case "liquidation": return "\(who) 打出\(an("liquidation"))，清算整套\(m.colorName(e["color"]?.string))"
        case "hugeWin": return "\(who) 打出\(an("hugeWin"))！"
        default: return "\(who) 打出\(an(action))"
        }
    }
}

struct LastOpp: Equatable { let turn: Int; let text: String }

/// 对方打出的那张牌在正中亮相（网页端 revealCard）
struct RevealInfo: Equatable, Identifiable {
    let id = UUID()
    let cardId: Int
    let text: String
    /// 冲着我来的（要我回应）：停久一点，说明是酒红底
    let hit: Bool
}

/// 亮相：四周暗一点，牌从对方那边翻着飞到正中、停一会儿，再缩小飞向右上（弃牌堆）淡出；牌下面一条黑底说明
struct RevealView: View {
    let info: RevealInfo
    let size: CGSize
    let done: () -> Void
    @State private var phase = 0

    var body: some View {
        let w = min(size.width * 0.46, 200)
        let h = w / Theme.cardRatio
        let cy = max(h / 2 + 64, size.height * 0.42)
        ZStack {
            RadialGradient(colors: [Theme.ink.opacity(0.06), Theme.ink.opacity(0.3)], center: UnitPoint(x: 0.5, y: 0.44), startRadius: 0, endRadius: max(size.width, size.height) * 0.7)
                .opacity(phase == 1 ? 1 : 0)
            CardView(cardId: info.cardId, width: w)
                .shadow(color: Theme.ink.opacity(0.32), radius: 30, y: 30)
                .rotation3DEffect(.degrees(phase == 0 ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .scaleEffect(phase == 0 ? 0.35 : phase == 1 ? 1 : 0.3)
                .position(x: phase == 2 ? size.width - 40 : size.width / 2, y: phase == 0 ? size.height * 0.16 : phase == 1 ? cy : size.height * 0.3)
                .opacity(phase == 2 ? 0 : 1)
            Text(info.text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(info.hit ? Theme.wineHi : Theme.ink))
                .shadow(color: Theme.ink.opacity(0.25), radius: 13, y: 10)
                .frame(maxWidth: size.width - 40)
                .position(x: size.width / 2, y: min(size.height - 60, cy + h / 2 + 16) + 18)
                .opacity(phase == 1 ? 1 : 0)
                .offset(y: phase == 0 ? 10 : phase == 2 ? -6 : 0)
        }
        .allowsHitTesting(false)
        .task {
            withAnimation(.easeOut(duration: 0.44)) { phase = 1 }
            try? await Task.sleep(for: .milliseconds(440 + (info.hit ? 900 : 650)))
            withAnimation(.easeInOut(duration: 0.38)) { phase = 2 }
            try? await Task.sleep(for: .milliseconds(400))
            done()
        }
        .accessibilityElement()
        .accessibilityLabel(info.text)
    }
}

/// 印章：从大到小砸下来，停一会儿，淡出
struct StampView: View {
    let stamp: StampInfo
    @State private var shown = false

    var body: some View {
        Text(stamp.text)
            .font(.system(size: stamp.tone == .gold ? 54 : stamp.tone == .good ? 46 : 44, weight: .black))
            .tracking(stamp.tone == .gold ? 0 : 1.8)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(stamp.tone == .gold ? Theme.ink : .white)
            .shadow(color: (stamp.tone == .red ? Color.clear : Theme.goldHi.opacity(0.6)), radius: 9)
            .padding(EdgeInsets(top: 14, leading: 34, bottom: 16, trailing: 34))
            .background {
                let shape = RoundedRectangle(cornerRadius: 24, style: .circular)
                ZStack {
                    switch stamp.tone {
                    case .red: shape.fill(Theme.wineGrad)
                    case .good: shape.fill(LinearGradient(colors: [Color(hex: 0x1f8a68), Theme.emerald, Color(hex: 0x0a3f30)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    case .gold: shape.fill(Theme.goldFace)
                    }
                    shape.strokeBorder(stamp.tone == .red ? Theme.goldHi : Color(hex: 0xf4e6c0), lineWidth: 3)
                }
                .padding(-3)
                .background(shape.fill(stamp.tone == .red ? Theme.wineDown : Theme.goldDeep).padding(-6))
                .shadow(color: (stamp.tone == .red ? Theme.wineDown : Theme.goldDeep).opacity(0.45), radius: 27, y: 22)
            }
            .scaleEffect(shown ? 1 : 1.7)
            .opacity(shown ? 1 : 0)
            .rotationEffect(.degrees(shown ? -4 : -10))
            .onAppear {
                withAnimation(.spring(response: 0.18, dampingFraction: 0.55)) { shown = true }
            }
            .allowsHitTesting(false)
            .accessibilityLabel(stamp.text)
    }
}
