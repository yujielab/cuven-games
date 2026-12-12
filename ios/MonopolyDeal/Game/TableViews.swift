import SwiftUI

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - 对手条

/// 对手：头像、名字、「手牌 5 · 银行 $8M · 1/3 套」，右边聊天和菜单
struct OpponentHeader: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        let opp = session.opponent
        let p = session.view?.players[safe: opp]
        let online = session.info?.player(opp)?.online ?? true
        HStack(spacing: 10) {
            Avatar(name: session.playerName(opp), seat: opp, size: 36, online: online)
                .overlay(alignment: .bottom) { SpeechBubble(session: session, seat: opp).offset(y: 44) }
            Button {
                table.panel = .bank(opp)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(session.playerName(opp)).font(.ui(15, .black)).lineLimit(1)
                        if !online { Text("离线").font(.ui(10, .heavy)).padding(.horizontal, 5).background(Capsule().fill(Color.white.opacity(0.2))) }
                    }
                    if let p {
                        Text("手牌 \(p.handCount) · 银行 \(money(p.bankTotal)) · \(p.fullCount)/\(session.view?.setsToWin ?? 3) 套")
                            .font(.ui(12, .bold))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityHint("看对手的银行")
            Spacer(minLength: 4)
            if let score = session.info?.score, score.count == 2, score[0] + score[1] > 0 {
                Text("\(score[session.me]) : \(score[opp])")
                    .font(.num(14))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Capsule().fill(Theme.veil))
                    .accessibilityLabel("战绩 \(score[session.me]) 比 \(score[opp])")
            }
            RoundIconButton(symbol: "face.smiling", label: "表情和聊天") { table.panel = .chat }
            RoundIconButton(symbol: "line.3.horizontal", label: "菜单") { table.panel = .menu }
        }
    }
}

/// 我的地产这一行的标题：「我的地产 · 1/3 套」和银行
struct MyHeader: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        let me = session.view?.players[safe: session.me]
        HStack(spacing: 6) {
            Text("我的地产").font(.ui(13, .black)).foregroundStyle(.white)
            Text("· \(me?.fullCount ?? 0)/\(session.view?.setsToWin ?? 3) 套").font(.ui(13, .bold)).foregroundStyle(Theme.muted)
            Spacer()
            Button { table.panel = .bank(session.me) } label: {
                BankChip(amount: me?.bankTotal ?? 0)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("我的银行 \(money(me?.bankTotal ?? 0))")
        }
        .frame(height: 26)
        .overlay(alignment: .topLeading) { SpeechBubble(session: session, seat: session.me).offset(y: -40) }
    }
}

struct BankChip: View {
    let amount: Int
    var label = "银行"

    var body: some View {
        HStack(spacing: 6) {
            if let id = Meta.current.cards.first(where: { $0.face == "money-5" })?.id {
                CardView(cardId: id, width: 15, shadow: false).rotationEffect(.degrees(-10))
            }
            Text(label).font(.ui(13, .black))
            Text(money(amount)).font(.num(18))
                .contentTransition(.numericText(value: Double(amount)))
                .animation(.snappy, value: amount)
        }
        .foregroundStyle(.white)
    }
}

// MARK: - 地产

/// 一位玩家桌上的地产：每套一列，牌往下错开叠（只露出上沿的色带），底边对齐，下面写「2/3」或「整套」
struct PropertyRow: View {
    let session: GameSession
    let table: TableState
    let player: Int
    let cardWidth: CGFloat
    let height: CGFloat

    var body: some View {
        let p = session.view?.players[safe: player]
        let sets = p?.sets ?? []
        let loose = p?.loose ?? []
        GeometryReader { g in
            let n = max(sets.count + (loose.isEmpty ? 0 : 1), 1)
            let w = min(cardWidth, (g.size.width - CGFloat(n + 1) * 6) / CGFloat(n))
            HStack(alignment: .bottom, spacing: 0) {
                Spacer(minLength: 2)
                ForEach(sets) { set in
                    SetStack(set: set, cardWidth: w)
                        .onTapGesture { tapped(set) }
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                    Spacer(minLength: 2)
                }
                if !loose.isEmpty {
                    LooseStack(ids: loose, cardWidth: w)
                    Spacer(minLength: 2)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .bottom)
            .animation(.spring(response: 0.4, dampingFraction: 0.78), value: sets)
        }
        .frame(height: height)
        .overlay {
            if sets.isEmpty && loose.isEmpty {
                Text(player == session.me ? "地产牌打出来会放在这里" : "\(session.playerName(player)) 还没有地产")
                    .font(.ui(13, .bold))
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private func tapped(_ set: PropSet) {
        guard player == session.me, session.myTurn else { return }
        // 自己回合点自己的地产：能调整的（多功能地产换颜色、房子挪地方）就打开调整面板
        if let mv = session.options?.moves?.cards.first(where: { set.cards.contains($0.cardId) }) {
            table.panel = .move(mv.cardId)
        }
    }
}

struct SetStack: View {
    let set: PropSet
    let cardWidth: CGFloat

    var body: some View {
        let ch = cardWidth / Theme.cardRatio
        let step = ch * 0.222
        let ids = set.cards + [set.house, set.hotel].compactMap { $0 }
        VStack(spacing: 4) {
            ZStack(alignment: .top) {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    CardView(cardId: id, width: cardWidth, asColor: set.color, shadow: i == ids.count - 1)
                        .offset(y: CGFloat(i) * step)
                }
            }
            .frame(width: cardWidth, height: ch + CGFloat(max(ids.count - 1, 0)) * step, alignment: .top)
            .shadow(color: set.full ? Theme.gold.opacity(0.95) : .clear, radius: 5)
            .overlay(alignment: .topTrailing) {
                if set.mortgage != nil {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Theme.navy))
                        .offset(x: 6, y: -6)
                }
            }
            Text(set.full ? "整套" : "\(set.cards.count)/\(set.size)")
                .font(.ui(11, .black))
                .foregroundStyle(set.full ? Theme.navy : .white)
                .padding(.horizontal, 7)
                .frame(height: 18)
                .background(Capsule().fill(set.full ? Theme.gold : Color.white.opacity(0.15)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Meta.current.colorName(set.color)) \(set.full ? "整套" : "\(set.cards.count)/\(set.size)")，租金 \(money(set.rent))")
    }
}

/// 没放在套上的房子 / 旅馆
struct LooseStack: View {
    let ids: [Int]
    let cardWidth: CGFloat

    var body: some View {
        let ch = cardWidth / Theme.cardRatio
        VStack(spacing: 4) {
            ZStack(alignment: .top) {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    CardView(cardId: id, width: cardWidth).offset(y: CGFloat(i) * ch * 0.222)
                }
            }
            .frame(width: cardWidth, height: ch + CGFloat(max(ids.count - 1, 0)) * ch * 0.222, alignment: .top)
            Text("待用").font(.ui(11, .black)).foregroundStyle(.white).padding(.horizontal, 7).frame(height: 18)
                .background(Capsule().fill(Color.white.opacity(0.15)))
        }
    }
}

// MARK: - 中间：牌堆、回合、弃牌堆

struct CenterStrip: View {
    let session: GameSession
    let table: TableState
    let cardWidth: CGFloat

    var body: some View {
        let v = session.view
        HStack(alignment: .center, spacing: 8) {
            VStack(spacing: 6) {
                ZStack {
                    ForEach(0..<3, id: \.self) { i in
                        CardView(cardId: nil, width: cardWidth, shadow: i == 2).offset(x: CGFloat(i) * 2, y: CGFloat(-i) * 2)
                    }
                }
                caption("牌堆 \(v?.deckCount ?? 0)")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("牌堆还剩 \(v?.deckCount ?? 0) 张")
            Spacer(minLength: 4)
            TurnStatus(session: session)
            Spacer(minLength: 4)
            Button { table.panel = .menu } label: {
                VStack(spacing: 6) {
                    if let top = v?.discardTop {
                        CardView(cardId: top, width: cardWidth)
                    } else {
                        RoundedRectangle(cornerRadius: cardWidth * 0.075, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                            .frame(width: cardWidth, height: cardWidth / Theme.cardRatio)
                    }
                    caption("弃牌堆")
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("弃牌堆 \(v?.discardCount ?? 0) 张")
        }
    }

    private func caption(_ s: String) -> some View {
        Text(s).font(.ui(11, .heavy)).foregroundStyle(Theme.muted)
    }
}

/// 回合台：「轮到你」、还能出几张、倒计时、本局分值
struct TurnStatus: View {
    let session: GameSession

    var body: some View {
        let v = session.view
        VStack(spacing: 8) {
            Text(title)
                .font(.ui(title.count > 6 ? 18 : 24, .black))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.opacity)
            if let v, v.phase == "play" {
                PlayPips(left: v.turn.playsLeft, max: v.turn.max)
                Text(v.turn.player == session.me ? "还能出 \(v.turn.playsLeft) 张" : "\(session.playerName(v.turn.player)) 还能出 \(v.turn.playsLeft) 张")
                    .font(.ui(12, .bold))
                    .foregroundStyle(Theme.muted)
            }
            HStack(spacing: 6) {
                if let stake = v?.stake, stake > 1 {
                    Text("本局 ×\(stake)")
                        .font(.ui(11, .black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Color(hex: 0x8b5cf6).opacity(0.9)))
                }
                ClockLabel(session: session)
            }
        }
        .animation(.snappy, value: title)
    }

    private var title: String {
        guard let v = session.view else { return "" }
        let me = session.me
        switch v.phase {
        case "gameOver": return "对局结束"
        case "respond":
            if let a = v.pending?.awaiting { return a == me ? "等你回应" : "等 \(session.playerName(a)) 回应" }
            return "等待回应"
        case "discard":
            return v.turn.player == me ? "弃牌" : "\(session.playerName(v.turn.player)) 在弃牌"
        default:
            return v.turn.player == me ? "轮到你" : "\(session.playerName(v.turn.player)) 出牌中"
        }
    }
}

/// 倒计时（回应、弃牌、出牌各有时限；只在剩 30 秒以内时显示数字）
struct ClockLabel: View {
    let session: GameSession

    var body: some View {
        if let end = session.clockDeadline, let c = session.clock {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, Int(end.timeIntervalSince(ctx.date).rounded(.up)))
                if left <= 30 {
                    HStack(spacing: 4) {
                        Image(systemName: "timer").font(.system(size: 11, weight: .bold))
                        Text("\(left)").font(.num(13)).monospacedDigit()
                    }
                    .foregroundStyle(left <= 10 ? Theme.navy : .white)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(left <= 10 ? Theme.gold : Theme.veil))
                    .accessibilityLabel("\(c.seat == session.me ? "你" : session.playerName(c.seat ?? 0))还剩 \(left) 秒")
                }
            }
        }
    }
}

/// 名字旁边的对话气泡（表情、聊天）
struct SpeechBubble: View {
    let session: GameSession
    let seat: Int
    @State private var shown: GameSession.Bubble?

    var body: some View {
        ZStack {
            if let b = shown {
                Text(b.text)
                    .font(b.text.count <= 2 ? .system(size: 26) : .ui(14, .heavy))
                    .foregroundStyle(Theme.navy)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.paper))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.navy, lineWidth: 2))
                    .fixedSize()
                    .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: shown?.id)
        .onChange(of: session.bubble?.id) { _, _ in
            guard let b = session.bubble, b.seat == seat else { return }
            shown = b
            Task {
                try? await Task.sleep(for: .seconds(2.6))
                if shown?.id == b.id { shown = nil }
            }
        }
        .allowsHitTesting(false)
        .zIndex(50)
    }
}

// MARK: - 宽屏右栏：选中的那张牌

struct SelectedPreview: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        if let id = table.selected, let c = Meta.current.card(id) {
            HStack(alignment: .center, spacing: 18) {
                CardView(cardId: id, width: 130)
                    .phaseAnimator([false, true]) { v, up in v.offset(y: up ? -4 : 4) } animation: { _ in .easeInOut(duration: 1.6) }
                VStack(alignment: .leading, spacing: 8) {
                    Text(c.zh).font(.ui(18, .black)).foregroundStyle(.white)
                    Text(CardText.describe(c)).font(.ui(13, .bold)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    if let h = session.options?.hand(id), let p = h.play, p.kind == "rent" {
                        ForEach(p.colors ?? [], id: \.color) { col in
                            HStack(spacing: 8) {
                                Circle().fill(Theme.propertyColor(col.color)).frame(width: 12, height: 12)
                                    .overlay(Circle().strokeBorder(Theme.navy, lineWidth: 1.5))
                                Text(Meta.current.colorName(col.color)).font(.ui(14, .black)).foregroundStyle(.white)
                                Spacer()
                                Text(money(col.amount ?? 0)).font(.num(20)).foregroundStyle(.white)
                            }
                        }
                    }
                }
                .frame(maxWidth: 260, alignment: .leading)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.95)))
        } else {
            VStack(spacing: 10) {
                TurnStatus(session: session)
                Text("点一张手牌，看看能怎么打").font(.ui(13, .bold)).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// 牌的说明文字
enum CardText {
    static func describe(_ c: CardMeta) -> String {
        let m = Meta.current
        if c.isMoney { return "存进银行当钱用，付款时拿出来" }
        if let a = c.action, let am = m.actions[a] { return am.text }
        if c.isRent {
            if c.any == true { return "选一种颜色向对手收租" }
            return "按\(c.propertyColors.map { m.colorName($0) }.joined(separator: "或"))收租"
        }
        if c.isWild {
            if c.any == true { return "可以当作任意颜色的地产；单独放不能收租" }
            return "可以当作\(c.propertyColors.map { m.colorName($0) }.joined(separator: "或"))的地产"
        }
        if let col = m.color(c.color) {
            let rents = col.rent.enumerated().map { "\($0.offset + 1) 张 \(money($0.element))" }.joined(separator: " · ")
            return "\(col.zh) · 集齐 \(col.size) 张成套\n租金：\(rents)"
        }
        return c.zh
    }
}
