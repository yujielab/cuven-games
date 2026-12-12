import SwiftUI

// MARK: - 叠在牌桌上的一切：出牌面板、回应、弃牌、结算、看牌

struct GameOverlays: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        ZStack {
            if let o = session.options, let r = o.respond {
                RespondLayer(session: session, table: table, respond: r)
                    .transition(.opacity)
                    .zIndex(20)
            } else if let o = session.options, let d = o.discard {
                PanelLayer(onDismiss: nil) {
                    DiscardPanel(session: session, count: d.count)
                }
                .zIndex(20)
            } else if let panel = table.panel {
                PanelLayer(onDismiss: { table.panel = nil }) {
                    switch panel {
                    case .play(let id): PlayPanel(session: session, table: table, cardId: id)
                    case .bank(let seat): BankPanel(session: session, seat: seat)
                    case .move(let id): MovePanel(session: session, table: table, cardId: id)
                    case .menu: MenuPanel(session: session, table: table)
                    case .chat: ChatPanel(session: session, table: table)
                    }
                }
                .zIndex(10)
            }
            if let v = session.view, v.isOver {
                ResultLayer(session: session).transition(.opacity).zIndex(30)
            }
            if let id = table.detail {
                CardDetailLayer(session: session, table: table, cardId: id).transition(.opacity).zIndex(40)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: table.panel)
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: session.options?.respond?.pendingId)
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: session.options?.discard?.count)
        .animation(.easeInOut(duration: 0.25), value: table.detail)
    }
}

/// 底部白色面板（v12 sheet2）：后面压暗，上沿一条小把手
struct PanelLayer<Content: View>: View {
    let onDismiss: (() -> Void)?
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(hex: 0x081e18).opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture { onDismiss?() }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("关闭")
            VStack(spacing: 0) {
                Capsule().fill(Theme.navy.opacity(0.18)).frame(width: 40, height: 5).padding(.top, 8)
                content()
                    .padding(.horizontal, 22)
                    .padding(.top, 14)
                    .padding(.bottom, 18)
            }
            .frame(maxWidth: 560)
            .foregroundStyle(Theme.navy)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                    .fill(Theme.paper)
                    .ignoresSafeArea(edges: .bottom)
                    .shadow(color: .black.opacity(0.25), radius: 20, y: -4)
            )
            .transition(.move(edge: .bottom))
        }
    }
}

/// 面板标题：左边一张小牌（或头像），标题，一行说明
struct PanelHeader: View {
    var cardId: Int?
    let title: String
    var subtitle: String?
    var trailing: AnyView?

    var body: some View {
        HStack(spacing: 12) {
            if let cardId { CardView(cardId: cardId, width: 42, shadow: false) }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.ui(20, .black)).lineLimit(2).minimumScaleFactor(0.8)
                if let subtitle { Text(subtitle).font(.ui(13, .bold)).foregroundStyle(Theme.navy.opacity(0.65)) }
            }
            Spacer(minLength: 0)
            if let trailing { trailing }
        }
    }
}

/// 面板底部：[取消] [主按钮]
struct PanelButtons: View {
    let title: String
    var enabled = true
    var cancel: (() -> Void)?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if let cancel {
                Button("取消", action: cancel).buttonStyle(.chunky(.secondary, height: 56)).frame(width: 110)
            }
            Button(title, action: action).buttonStyle(.chunky(.primary, height: 56)).disabled(!enabled)
        }
        .padding(.top, 18)
    }
}

/// 小标题（「银行里的钱」）
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.ui(13, .heavy)).foregroundStyle(Theme.navy.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 可以选的一张牌（选中抬起、右上角一个勾）
struct PickCard: View {
    let cardId: Int
    var width: CGFloat = 64
    var asColor: String?
    let selected: Bool
    var enabled = true
    var mark: String = "checkmark"
    var markColor: Color = Theme.mint
    let tap: () -> Void

    var body: some View {
        CardView(cardId: cardId, width: width, asColor: asColor)
            .offset(y: selected ? -10 : 0)
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: mark)
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(markColor))
                        .overlay(Circle().strokeBorder(Theme.navy, lineWidth: 2))
                        .offset(x: 8, y: -18)
                }
            }
            .opacity(enabled ? 1 : 0.4)
            .onTapGesture {
                guard enabled else { return }
                Haptics.select()
                tap()
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: selected)
            .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// 颜色圆点
struct ColorDot: View {
    let color: String?
    var size: CGFloat = 14
    var body: some View {
        Circle().fill(Theme.propertyColor(color)).frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Theme.navy, lineWidth: 1.5))
    }
}

// MARK: - 出牌面板

struct PlayPanel: View {
    let session: GameSession
    let table: TableState
    let cardId: Int

    @State private var color: String?
    @State private var setId: Int?
    @State private var doubles = 0
    @State private var bet: Int?
    @State private var target: Int?
    @State private var give: Int?

    var body: some View {
        let h = session.options?.hand(cardId)
        let p = h?.play
        let c = Meta.current.card(cardId)
        VStack(alignment: .leading, spacing: 0) {
            if let p, let c {
                switch p.kind {
                case "property": propertyBody(p, c)
                case "rent": rentBody(p, c)
                case "debtCollector", "birthday": collectBody(p, c)
                case "house", "hotel": buildBody(p, c)
                case "slyDeal": stealBody(p, c)
                case "forcedDeal": swapBody(p, c)
                case "dealBreaker", "liquidation": setTargetBody(p, c)
                default:
                    PanelHeader(cardId: cardId, title: c.zh, subtitle: CardText.describe(c))
                    PanelButtons(title: "打出", cancel: close) { send(.action(cardId)) }
                }
            } else {
                PanelHeader(cardId: cardId, title: c?.zh ?? "", subtitle: "这张牌现在打不出去")
                PanelButtons(title: "知道了", action: close)
            }
        }
    }

    private func close() { table.panel = nil }

    /// 地产能放的地方：每种颜色的每一套，外加「新开一套」
    static func placements(_ colors: [PlayColor]) -> [(String, Int?)] {
        var out: [(String, Int?)] = []
        for col in colors {
            for id in col.setIds ?? [] { out.append((col.color, id)) }
            out.append((col.color, nil))
        }
        return out
    }

    private func send(_ a: GameAction) { PlayFlow.send(a, session: session, table: table) }

    private var opponent: PlayerView? { session.view?.players[safe: session.opponent] }
    private var mine: PlayerView? { session.view?.players[safe: session.me] }

    // 地产：选颜色（多功能地产）/ 选放进哪一套
    @ViewBuilder
    private func propertyBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        PanelHeader(cardId: cardId, title: "放到哪种颜色", subtitle: c.isWild ? "多功能地产可以当作任一种颜色" : "选一套放进去")
        let options = PlayPanel.placements(p.colors ?? [])
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let have = opt.1.flatMap { id in mine?.sets.first { $0.id == id } }
                let sel = color == opt.0 && setId == opt.1
                ChoiceTile(selected: sel) {
                    HStack(spacing: 6) {
                        ColorDot(color: opt.0)
                        Text(Meta.current.colorName(opt.0)).font(.ui(15, .black))
                    }
                    Text(have.map { "放进 \($0.cards.count)/\($0.size) 那套" } ?? "新开一套").font(.ui(12, .bold)).foregroundStyle(Theme.navy.opacity(0.6))
                } tap: {
                    color = opt.0
                    setId = opt.1
                }
            }
        }
        .padding(.top, 16)
        PanelButtons(title: "放下", enabled: color != nil, cancel: close) {
            if let color { send(.property(cardId, color: color, setId: setId)) }
        }
    }

    // 租金：选颜色、叠租金翻倍、赌一把（v12 Target）
    @ViewBuilder
    private func rentBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        let cols = p.colors ?? []
        let chosen = color ?? cols.max { ($0.amount ?? 0) < ($1.amount ?? 0) }?.color
        let base = cols.first { $0.color == chosen }?.amount ?? 0
        let total = base * (1 << doubles)
        PanelHeader(cardId: cardId, title: cols.count > 1 ? "收租：选一种颜色" : "收租", subtitle: "按这套的张数向\(session.playerName(session.opponent))收钱")
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(cols, id: \.color) { col in
                ChoiceTile(selected: chosen == col.color) {
                    HStack(spacing: 6) {
                        ColorDot(color: col.color)
                        Text(Meta.current.colorName(col.color)).font(.ui(14, .black))
                    }
                    Text(money(col.amount ?? 0)).font(.num(28))
                } tap: { color = col.color }
            }
        }
        .padding(.top, 16)
        if let maxD = p.maxDoubles, maxD > 0 {
            HStack(spacing: 12) {
                if let d = p.doubleIds?.first { CardView(cardId: d, width: 30, shadow: false) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("叠「租金翻倍」").font(.ui(15, .black))
                    Text("每张多用 1 次出牌 · \(money(base)) → \(money(base * (1 << max(doubles, 1))))").font(.ui(12, .bold)).foregroundStyle(Theme.navy.opacity(0.6))
                }
                Spacer()
                Stepper("", value: $doubles, in: 0...maxD).labelsHidden()
                Text("×\(1 << doubles)").font(.num(18)).frame(width: 34)
            }
            .padding(.top, 16)
        }
        betPicker(p.bets ?? [], amount: total)
        PanelButtons(title: "收租 \(money(total))" + (bet.map { " · 押×\($0)" } ?? ""), enabled: chosen != nil, cancel: close) {
            guard let chosen else { return }
            let ids = Array((p.doubleIds ?? []).prefix(doubles))
            send(GameAction(type: "PLAY_ACTION", cardId: cardId, color: chosen, doubles: ids.isEmpty ? nil : ids, bet: bet))
        }
    }

    // 讨债、生日：能赌一把时才会打开这个面板
    @ViewBuilder
    private func collectBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        PanelHeader(cardId: cardId, title: c.zh, subtitle: "向\(session.playerName(session.opponent))收 \(money(p.amount ?? 0))")
        betPicker(p.bets ?? [], amount: p.amount ?? 0)
        PanelButtons(title: "收 \(money(p.amount ?? 0))" + (bet.map { " · 押×\($0)" } ?? ""), cancel: close) {
            send(GameAction(type: "PLAY_ACTION", cardId: cardId, bet: bet))
        }
    }

    /// 赌一把（本回合一次）：不赌 / ×2 / ×3 …
    @ViewBuilder
    private func betPicker(_ bets: [Int], amount: Int) -> some View {
        if !bets.isEmpty {
            SectionLabel(text: "赌一把（本回合一次）").padding(.top, 18)
            HStack(spacing: 8) {
                SegmentButton(title: "不赌", on: bet == nil) { bet = nil }
                ForEach(bets, id: \.self) { b in
                    SegmentButton(title: "×\(b)", on: bet == b) { bet = b }
                }
            }
            .padding(.top, 8)
            Text(bet.map { "押 ×\($0)：赢了收 \(money(amount * $0))，输了这几张牌作废" } ?? "不赌：照常收钱")
                .font(.ui(12, .bold))
                .foregroundStyle(Theme.navy.opacity(0.6))
                .padding(.top, 8)
        }
    }

    // 房子、旅馆：选一套完整的
    @ViewBuilder
    private func buildBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        PanelHeader(cardId: cardId, title: p.kind == "hotel" ? "旅馆盖在哪一套" : "房子盖在哪一套", subtitle: CardText.describe(c))
        let sets = (p.setIds ?? []).compactMap { id in mine?.sets.first { $0.id == id } }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(sets) { s in
                ChoiceTile(selected: setId == s.id) {
                    HStack(spacing: 6) {
                        ColorDot(color: s.color)
                        Text(Meta.current.colorName(s.color)).font(.ui(14, .black))
                    }
                    Text("租金 \(money(s.rent))").font(.ui(12, .bold)).foregroundStyle(Theme.navy.opacity(0.6))
                } tap: { setId = s.id }
            }
        }
        .padding(.top, 16)
        PanelButtons(title: p.kind == "hotel" ? "盖旅馆" : "盖房子", enabled: setId != nil, cancel: close) {
            if let setId { send(GameAction(type: "PLAY_ACTION", cardId: cardId, setId: setId)) }
        }
    }

    // 狡猾交易：拿对手 1 张（整套里的拿不了）（v12 Steal）
    @ViewBuilder
    private func stealBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        PanelHeader(cardId: cardId, title: "狡猾交易：拿 1 张地产", subtitle: "整套里的拿不了")
        OpponentSetsPicker(sets: opponent?.sets ?? [], allowed: Set(p.targets ?? []), selected: target) { target = $0 }
            .padding(.top, 14)
        PanelButtons(title: target.flatMap { Meta.current.card($0) }.map { "拿走「\($0.zh)」" } ?? "点一张对手的地产", enabled: target != nil, cancel: close) {
            if let target { send(GameAction(type: "PLAY_ACTION", cardId: cardId, targetCardId: target)) }
        }
    }

    // 强买强卖：先选对手的一张，再选自己拿去换的一张
    @ViewBuilder
    private func swapBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        PanelHeader(cardId: cardId, title: "强买强卖：一张换一张", subtitle: "都不能出自完整的套")
        SectionLabel(text: "要\(session.playerName(session.opponent))的").padding(.top, 14)
        OpponentSetsPicker(sets: opponent?.sets ?? [], allowed: Set(p.take ?? []), selected: target) { target = $0 }
            .padding(.top, 6)
        SectionLabel(text: "拿我的这张去换").padding(.top, 12)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(p.give ?? [], id: \.self) { id in
                    let col = mine?.sets.first { $0.cards.contains(id) }?.color
                    PickCard(cardId: id, width: 56, asColor: col, selected: give == id) { give = id }
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
        }
        PanelButtons(title: "交换", enabled: target != nil && give != nil, cancel: close) {
            if let target, let give { send(GameAction(type: "PLAY_ACTION", cardId: cardId, targetCardId: target, giveCardId: give)) }
        }
    }

    // 交易破坏者 / 清算：选对手一整套
    @ViewBuilder
    private func setTargetBody(_ p: PlayOption, _ c: CardMeta) -> some View {
        PanelHeader(cardId: cardId, title: p.kind == "liquidation" ? "清算：选一整套" : "交易破坏者：抢一整套",
                    subtitle: p.kind == "liquidation" ? "连同房子旅馆一起清空，并弃掉对手全部手牌" : "连同房子和旅馆一起拿走")
        let targets = Set(p.targets ?? [])
        let sets = (opponent?.sets ?? []).filter { targets.contains($0.id) }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 16) {
                ForEach(sets) { s in
                    SetStack(set: s, cardWidth: 56)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 14).strokeBorder(target == s.id ? Theme.gold : .clear, lineWidth: 3))
                        .onTapGesture { Haptics.select(); target = s.id }
                }
            }
            .padding(.vertical, 14)
        }
        PanelButtons(title: p.kind == "liquidation" ? "清算" : "抢走这一套", enabled: target != nil, cancel: close) {
            if let target { send(GameAction(type: "PLAY_ACTION", cardId: cardId, targetSetId: target)) }
        }
    }
}

/// 对手的地产，按套分组，能拿的才能点
struct OpponentSetsPicker: View {
    let sets: [PropSet]
    let allowed: Set<Int>
    let selected: Int?
    let pick: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(sets) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            ColorDot(color: s.color, size: 11)
                            Text("\(Meta.current.colorName(s.color)) \(s.full ? "整套" : "\(s.cards.count)/\(s.size)")")
                                .font(.ui(12, .black))
                        }
                        HStack(spacing: -26) {
                            ForEach(s.cards, id: \.self) { id in
                                PickCard(cardId: id, width: 60, asColor: s.color, selected: selected == id, enabled: allowed.contains(id)) { pick(id) }
                            }
                        }
                    }
                    .opacity(s.cards.contains(where: { allowed.contains($0) }) ? 1 : 0.45)
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
        }
    }
}

/// 两列的选择块（颜色、套）
struct ChoiceTile<Content: View>: View {
    let selected: Bool
    @ViewBuilder let content: () -> Content
    let tap: () -> Void

    var body: some View {
        Button {
            Haptics.select()
            tap()
        } label: {
            VStack(alignment: .leading, spacing: 4) { content() }
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? Color(hex: 0xfff4cc) : Theme.paper))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? Theme.navy : Theme.navy.opacity(0.15), lineWidth: selected ? 2.5 : 2))
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? Theme.navy : .clear).offset(y: 4))
                .foregroundStyle(Theme.navy)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 分段按钮（不赌 / ×2 / ×3 …）
struct SegmentButton: View {
    let title: String
    let on: Bool
    /// 夜场（紫底）上用：没选中是半透明白，选中是金色
    var dark = false
    let tap: () -> Void

    var body: some View {
        Button {
            Haptics.select()
            tap()
        } label: {
            Text(title)
                .font(.ui(15, .black))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(on ? (dark ? Theme.navy : .white) : (dark ? .white : Theme.navy))
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var fill: Color {
        if dark { return on ? Theme.goldLight : Color.white.opacity(0.12) }
        return on ? Theme.navy : Theme.navy.opacity(0.06)
    }
}

// MARK: - 银行、调整地产、菜单、聊天

struct BankPanel: View {
    let session: GameSession
    let seat: Int

    var body: some View {
        let p = session.view?.players[safe: seat]
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: seat == session.me ? "我的银行" : "\(session.playerName(seat)) 的银行",
                        subtitle: "共 \(money(p?.bankTotal ?? 0)) · \(p?.bank.count ?? 0) 张")
            if let bank = p?.bank, !bank.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(bank, id: \.self) { CardView(cardId: $0, width: 64) }
                    }
                    .padding(.vertical, 16)
                    .padding(.horizontal, 4)
                }
            } else {
                Text("银行里还没有钱").font(.ui(14, .bold)).foregroundStyle(Theme.navy.opacity(0.6)).padding(.vertical, 30)
            }
        }
    }
}

/// 调整自己的地产：多功能地产换颜色 / 挪到另一套
struct MovePanel: View {
    let session: GameSession
    let table: TableState
    let cardId: Int

    var body: some View {
        let mv = session.options?.moves?.cards.first { $0.cardId == cardId }
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(cardId: cardId, title: "调整这张地产", subtitle: "不占出牌次数")
            if let mv {
                VStack(spacing: 10) {
                    ForEach(Array(mv.targets.enumerated()), id: \.offset) { _, t in
                        if t.auto {
                            moveButton("改成\(Meta.current.colorName(t.color))", color: t.color) {
                                PlayFlow.send(GameAction(type: "MOVE_CARD", cardId: cardId, color: t.color), session: session, table: table)
                            }
                        }
                        ForEach(t.setIds, id: \.self) { sid in
                            moveButton("挪到另一套\(Meta.current.colorName(t.color))", color: t.color) {
                                PlayFlow.send(GameAction(type: "MOVE_CARD", cardId: cardId, color: t.color, setId: sid), session: session, table: table)
                            }
                        }
                    }
                }
                .padding(.top, 16)
            }
            PanelButtons(title: "不调整") { table.panel = nil }
        }
    }

    private func moveButton(_ title: String, color: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ColorDot(color: color)
                Text(title).font(.ui(15, .black))
                Spacer()
                Image(systemName: "arrow.right").font(.system(size: 13, weight: .heavy))
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.navy.opacity(0.15), lineWidth: 2))
        }
        .buttonStyle(.plain)
    }
}

struct MenuPanel: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    let table: TableState
    @State private var confirmResign = false
    @State private var haptics = Profile.haptics

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("房间 \(session.roomId)").font(.ui(20, .black))
                Spacer()
                if let s = session.info?.score, s.count == 2 {
                    Text("战绩 \(s[session.me]) : \(s[session.opponent])").font(.num(14))
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Capsule().fill(Color(hex: 0xf3ecdc)))
                }
            }
            Toggle(isOn: $haptics) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("触感").font(.ui(15, .black))
                    Text("出牌、收钱、被抢时震一下").font(.ui(12, .bold)).foregroundStyle(Theme.navy.opacity(0.6))
                }
            }
            .tint(Theme.mint)
            .onChange(of: haptics) { _, v in Profile.haptics = v }
            .padding(.top, 14)
            if let o = session.options, let r = o.raise, o.canEndTurn {
                Button("加注：本局 ×\(r.from) → ×\(r.stake)") {
                    PlayFlow.send(.raise, session: session, table: table)
                }
                .buttonStyle(.chunky(.secondary, height: 50))
                .padding(.top, 14)
            }
            SectionLabel(text: "弃牌堆 \(session.view?.discardCount ?? 0) 张").padding(.top, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: -12) {
                    ForEach(Array((session.view?.discard ?? []).suffix(12).reversed()), id: \.self) { id in
                        CardView(cardId: id, width: 56)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 4)
            }
            HStack {
                if session.options?.canResign == true {
                    Button("认输") { confirmResign = true }.foregroundStyle(Theme.danger)
                }
                Spacer()
                Button("离开房间") { app.leave() }
            }
            .font(.ui(16, .heavy))
            .frame(minHeight: 44)
            .padding(.top, 10)
        }
        .confirmationDialog("确定认输吗？", isPresented: $confirmResign, titleVisibility: .visible) {
            Button("认输", role: .destructive) { PlayFlow.send(.resign, session: session, table: table) }
        } message: {
            Text("这一局算对方赢")
        }
    }
}

struct ChatPanel: View {
    let session: GameSession
    let table: TableState
    @State private var text = ""
    private let emotes = ["👍", "😂", "😮", "😭", "😤", "🎉", "😎", "🤔", "😱", "🙏", "🔥", "💰"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(emotes, id: \.self) { e in
                    Button {
                        session.emote(e)
                        Haptics.tap()
                        table.panel = nil
                    } label: {
                        Text(e).font(.system(size: 26)).frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(hex: 0xf3ecdc)))
                    }
                    .buttonStyle(.plain)
                }
            }
            if !session.chat.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(session.chat.suffix(4)) { m in
                        Text("\(m.seat == session.me ? "我" : session.playerName(m.seat))：\(m.text)")
                            .font(.ui(13, .bold))
                            .foregroundStyle(Theme.navy.opacity(0.7))
                    }
                }
                .padding(.top, 12)
            }
            HStack(spacing: 8) {
                TextField("说点什么…", text: $text)
                    .font(.ui(15, .bold))
                    .submitLabel(.send)
                    .onSubmit(sendText)
                Button("发送", action: sendText)
                    .buttonStyle(.chunky(.primary, height: 38, expand: false))
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(height: 50)
            .background(Capsule().fill(Color(hex: 0xf3ecdc)))
            .padding(.top, 12)
        }
    }

    private func sendText() {
        session.sendChat(text)
        text = ""
        table.panel = nil
    }
}

// MARK: - 看牌（长按放大）

struct CardDetailLayer: View {
    let session: GameSession
    let table: TableState
    let cardId: Int

    var body: some View {
        let c = Meta.current.card(cardId)
        ZStack {
            Color(hex: 0x081e18).opacity(0.82).ignoresSafeArea()
                .onTapGesture { table.detail = nil }
            VStack(spacing: 18) {
                Text("长按看牌 · 点空白处关闭").font(.ui(13, .bold)).foregroundStyle(Theme.muted)
                CardView(cardId: cardId, width: 226)
                    .phaseAnimator([false, true]) { v, up in v.offset(y: up ? -5 : 5) } animation: { _ in .easeInOut(duration: 1.6) }
                    .shadow(color: .black.opacity(0.45), radius: 22, y: 24)
                if let c {
                    Text(c.zh).font(.ui(24, .black)).foregroundStyle(.white)
                    Text(CardText.describe(c)).font(.ui(14, .bold)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                if let o = session.options, let h = o.hand(cardId), o.canEndTurn, session.view?.phase == "play" {
                    HStack(spacing: 12) {
                        if h.bank, c?.isMoney == false {
                            Button("存银行 \(money(c?.value ?? 0))") { table.detail = nil; PlayFlow.bank(cardId, session: session, table: table) }
                                .buttonStyle(.chunky(.secondary, height: 56))
                        }
                        if PlayFlow.canPlay(h, options: o) {
                            Button("打出去") {
                                table.detail = nil
                                table.selected = cardId
                                PlayFlow.play(cardId, session: session, table: table)
                            }
                            .buttonStyle(.chunky(.primary, height: 56))
                        }
                    }
                    .padding(.horizontal, 24)
                }
            }
            .frame(maxWidth: 520)
        }
    }
}
