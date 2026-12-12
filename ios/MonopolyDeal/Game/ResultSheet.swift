import SwiftUI

/// 结束页（网页端 over）：谁赢了、为什么、比分、成就和亮点、两边的数据表；再来一局 / 回到首页
struct ResultSheet: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    let table: TableState

    var body: some View {
        let v = session.view
        let r = v?.result
        let me = session.me, opp = session.opponent
        let won = r?.winner == me
        let title = r?.winner == nil ? "平局" : won ? "你赢了" : "\(session.playerName(opp)) 赢了"
        SheetPage {
            SheetTitle(title: title, sub: why(r, won: won, turns: r?.turn ?? v?.turn.number ?? 0))
            ScoreLine(session: session).padding(.top, 12)
            let badges = Badges.list(session, seat: me, won: won)
            if !badges.isEmpty {
                ChipRow {
                    ForEach(badges, id: \.text) { b in
                        HStack(spacing: 8) {
                            if let art = b.art { ArtImage(name: art, size: 26) } else { Image(systemName: b.icon).font(.system(size: 16, weight: .semibold)) }
                            Text(b.text).font(.ui(15, .bold))
                        }
                        .foregroundStyle(b.award ? Theme.goldHi : Theme.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(Capsule().fill(b.award ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(Theme.goldFace)))
                        .overlay(Capsule().strokeBorder(b.award ? Theme.gold : .clear, lineWidth: 1.5))
                    }
                }
                .padding(.top, 14)
            }
            statsTable.padding(.top, 18)
        } acts: {
            HStack(spacing: 10) {
                let b = MainButton.state(session, table: table)
                Button(b.label) { b.action() }.buttonStyle(.wine).disabled(b.disabled)
                Button("回到首页") { app.leave() }.buttonStyle(.mist)
            }
        }
    }

    private func why(_ r: GameResult?, won: Bool, turns: Int) -> String {
        let need = session.view?.setsToWin ?? 3
        let reason: String
        switch r?.reason {
        case "sets": reason = "凑齐了 \(need) 套不同颜色的完整地产。"
        case "resign": reason = won ? "对方认输了。" : "你认输了。"
        case "away": reason = won ? "对方离线太久，判你获胜。" : "你离线太久，被判负。"
        case "fold": reason = won ? "对方弃牌了。" : "你弃牌了。"
        case "stalemate", "turns": reason = "按桌面价值判定。"
        default: reason = ""
        }
        let stake = (r?.stake ?? 1) > 1 ? "这局 ×\(r!.stake!)。" : ""
        return reason + stake + "共 \(turns) 回合。"
    }

    private var statsTable: some View {
        let ps = session.view?.players ?? []
        let a = ps[safe: session.me]?.stats, b = ps[safe: session.opponent]?.stats
        let rows: [(String, (PlayerStats?) -> String)] = [
            ("出牌", { "\($0?.cardsPlayed ?? 0)" }),
            ("收到", { "\($0?.received ?? 0)M" }),
            ("付出", { "\($0?.paid ?? 0)M" }),
            ("单笔最高", { "\($0?.biggestHit ?? 0)M" }),
            ("狡猾交易 / 强买强卖成功", { "\($0?.steals ?? 0)" }),
            ("交易破坏者成功", { "\($0?.setsStolen ?? 0)" }),
            ("打出「反对行动」", { "\($0?.justSayNo ?? 0)" }),
            ("赌一把（赢 / 次）", { "\($0?.betsWon ?? 0) / \($0?.bets ?? 0)" }),
        ]
        return VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("我").frame(width: 70, alignment: .trailing)
                Text(session.playerName(session.opponent)).lineLimit(1).frame(width: 70, alignment: .trailing)
            }
            .font(.ui(14, .semibold))
            .foregroundStyle(Theme.ink2)
            .padding(.bottom, 8)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.0).foregroundStyle(Theme.ink2)
                    Spacer()
                    Text(row.1(a)).frame(width: 70, alignment: .trailing)
                    Text(row.1(b)).frame(width: 70, alignment: .trailing)
                }
                .font(.ui(16))
                .monospacedDigit()
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0xf3f3f3)).frame(height: 1) }
            }
        }
        .padding(.horizontal, 4)
    }
}

/// 成就和亮点（网页端 awards + highlights）
@MainActor
enum Badges {
    struct Badge {
        let text: String
        var icon = "dollarsign.circle.fill"
        var art: String?
        var award = false
    }

    static let awardNames = ["emoteMaster": "表情大师", "thief": "超级大盗", "destroyer": "破坏大师", "vault": "超级金库"]

    static func list(_ s: GameSession, seat: Int, won: Bool) -> [Badge] {
        guard let p = s.view?.players[safe: seat] else { return [] }
        var out: [Badge] = (p.awards ?? []).compactMap { a in awardNames[a].map { Badge(text: $0, art: a, award: true) } }
        let st = p.stats
        var hi: [Badge] = []
        if let x = st?.biggestHit, x >= 8 { hi.append(Badge(text: "收租王：一次收了 \(x)M")) }
        if let x = st?.setsStolen, x >= 1 { hi.append(Badge(text: "大盗：抢下 \(x) 整套", icon: "crown.fill")) }
        if let x = st?.steals, x >= 2 { hi.append(Badge(text: "妙手：偷换成功 \(x) 次", icon: "hand.raised.fill")) }
        if let x = st?.justSayNo, x >= 2 { hi.append(Badge(text: "铁壁：反对了 \(x) 次", icon: "shield.fill")) }
        if let x = st?.betsWon, x >= 2 { hi.append(Badge(text: "赌神：赌赢 \(x) 次", icon: "dice.fill")) }
        if let x = st?.received, x >= 20 { hi.append(Badge(text: "财神：一共收了 \(x)M")) }
        if !won, let x = st?.paid, x >= 12 { hi.append(Badge(text: "扛住了 \(x)M 的进攻", icon: "shield.fill")) }
        out += hi.prefix(3)
        return out
    }
}
