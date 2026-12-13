import SwiftUI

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
                // 赌一把：拉杆、转轮、停下，赢了翻倍 / 头奖，没中落空
                sfx.play("lever")
                for k in 0..<10 { sfx.play("reel", delay: 0.25 + Double(k) * 0.09) }
                for k in 0..<3 { sfx.play("reelStop", delay: 1.0 + Double(k) * 0.35) }
                if r["won"]?.bool == true {
                    let mult = Double(r["mult"]?.int ?? 2)
                    sfx.play(mult >= 4 ? "jackpot" : "double", delay: 1.8, arg: log2(max(2, mult)))
                    sfx.play("chips", delay: 1.92)
                    if (r["jackpot"]?.int ?? 0) > 0 { sfx.play("jackpot", delay: 2.4) }
                } else {
                    sfx.play("bust", delay: 1.8)
                }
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
