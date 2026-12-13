import SwiftUI

// MARK: - 面板宿主

/// 牌桌上的底部面板（网页端 .sheet）：回应 / 弃牌优先（轮到我时自动弹出，可以收起再从主按钮打开），其次是自己点开的面板
struct GameSheets: View {
    let session: GameSession
    let table: TableState

    enum Shown: Equatable {
        case respond(Int)
        case discard(Int)
        case table(TableState.Sheet)
    }

    private var shown: Shown? {
        if table.sheet == .result { return .table(.result) }
        if !table.answerHidden, let r = session.options?.respond { return .respond(r.pendingId) }
        if !table.answerHidden, let d = session.options?.discard { return .discard(d.count) }
        return table.sheet.map { .table($0) }
    }

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 600 && g.size.width > g.size.height * 0.9
            let s = shown
            ZStack(alignment: wide ? .bottomTrailing : .bottom) {
                if let s {
                    Theme.ink.opacity(0.22)
                        .ignoresSafeArea()
                        .onTapGesture { dismiss(s) }
                        .transition(.opacity)
                    SheetBox(maxHeight: g.size.height * 0.9 + g.safeAreaInsets.bottom) {
                        content(s)
                    }
                    .frame(maxWidth: wide ? min(560, g.size.width / 2) : 560)
                    .transition(.move(edge: .bottom))
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: wide ? .bottomTrailing : .bottom)
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: s)
        }
    }

    private func dismiss(_ s: Shown) {
        switch s {
        case .respond, .discard: withAnimation { table.answerHidden = true }
        case .table: table.close()
        }
    }

    @ViewBuilder
    private func content(_ s: Shown) -> some View {
        switch s {
        case .respond:
            if let r = session.options?.respond { RespondSheet(session: session, table: table, respond: r) }
        case .discard(let n):
            DiscardSheet(session: session, count: n)
        case .table(let t):
            switch t {
            case .card(let id): CardSheet(session: session, table: table, cardId: id)
            case .play(let id): PickSheet(session: session, table: table, cardId: id)
            case .bank(let seat): BankSheet(session: session, seat: seat)
            case .move(let id): MoveSheet(session: session, table: table, cardId: id)
            case .setPick(let seat, let setId): SetPickSheet(session: session, table: table, seat: seat, setId: setId)
            case .drawer: DrawerSheet(session: session, table: table)
            case .result: ResultSheet(session: session, table: table)
            }
        }
    }
}

/// 白色底部面板：圆角 28，上沿一条小把手；内容太高就滚动
struct SheetBox<Content: View>: View {
    var maxHeight: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(Color(hex: 0xd6d5d4)).frame(width: 38, height: 5).frame(height: 30)
            content()
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .frame(maxHeight: maxHeight, alignment: .bottom)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Theme.paper)
                .shadow(color: Theme.ink.opacity(0.1), radius: 20, y: -8)
                .ignoresSafeArea(edges: .bottom)
        )
        .foregroundStyle(Theme.ink)
    }
}

/// 面板的版式：上面可以滚的正文，下面固定的按钮（网页端 .sbody + .acts）
struct SheetPage<Content: View, Acts: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let acts: () -> Acts

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                inner
                ScrollView(showsIndicators: false) { inner }.scrollBounceBehavior(.basedOnSize)
            }
            VStack(spacing: 10) { acts() }
                .padding(.horizontal, 20)
                .padding(.top, 14)
        }
    }

    private var inner: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
    }
}

/// 面板标题（h3 22 粗）+ 说明（15 灰）
struct SheetTitle: View {
    let title: String
    var sub: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.ui(22, .bold)).fixedSize(horizontal: false, vertical: true)
            if let sub, !sub.isEmpty { Text(sub).font(.ui(15)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 小标题（网页端 .group）
struct GroupLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.ui(13)).foregroundStyle(Theme.ink2).padding(.top, 14).padding(.bottom, 6)
    }
}

/// 选项胶囊（网页端 .chip）：选中是酒红底白字；gold 是赌一把（选中是曜石黑底香槟字）
struct ChipButton: View {
    let title: String
    var dot: String?
    let on: Bool
    var gold = false
    let tap: () -> Void

    var body: some View {
        Button {
            Haptics.select()
            tap()
        } label: {
            HStack(spacing: 8) {
                if let dot {
                    Circle().fill(Theme.propertyColor(dot)).frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(.white.opacity(on ? 0.85 : 0), lineWidth: 2))
                }
                Text(title).font(.ui(15, .semibold))
            }
            .foregroundStyle(on ? (gold ? Theme.goldHi : .white) : Theme.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Capsule().fill(on ? (gold ? Theme.ink : Theme.wine) : Theme.mist))
            .overlay(Capsule().strokeBorder(on && gold ? Theme.gold : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 一排能换行的胶囊
struct ChipRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        FlowLayout(spacing: 8) { content() }
    }
}

/// 简单的换行排布
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, w: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            w = max(w, x - spacing)
        }
        return CGSize(width: proposal.width ?? w, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

/// 可以选的一张牌（网页端 .tile：选中抬起 4 点、右上角酒红的勾）
struct TileCard: View {
    let cardId: Int
    var width: CGFloat = 64
    var asColor: String?
    let on: Bool
    var enabled = true
    var mark = "checkmark"
    let tap: () -> Void

    var body: some View {
        CardView(cardId: cardId, width: width, asColor: asColor)
            .shadow(color: on ? Theme.wine.opacity(0.38) : .clear, radius: 11, y: 8)
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: mark)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.wine))
                        .offset(x: 6, y: -6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .offset(y: on ? -4 : 0)
            .opacity(enabled ? 1 : 0.4)
            .onTapGesture {
                guard enabled else { return }
                Haptics.select()
                tap()
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.7), value: on)
            .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - 看牌 + 怎么打（点手牌）

/// 点手牌（网页端选中手牌的面板）：左边大牌、右边名字和说明；能打就在下面列出打法（收租的颜色、叠租金翻倍、赌一把直接在这里选）
struct CardSheet: View {
    let session: GameSession
    let table: TableState
    let cardId: Int

    @State private var color: String?
    @State private var doubles = 0
    @State private var bet: Int?

    var body: some View {
        let c = Meta.current.card(cardId)
        let o = session.options
        let h = o?.hand(cardId)
        let myTurn = o?.canEndTurn == true && session.view?.phase == "play"
        let p = myTurn && (o?.playsLeft ?? 0) > 0 ? h?.play : nil
        SheetPage {
            HStack(alignment: .top, spacing: 16) {
                CardView(cardId: cardId, width: 150)
                VStack(alignment: .leading, spacing: 8) {
                    Text(c?.zh ?? "").font(.ui(22, .bold))
                    Text(desc(c)).font(.ui(15)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                    let note = Self.note(c, p: p, myTurn: myTurn, session: session)
                    if !note.isEmpty { Text(note).font(.ui(15)).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(.top, 4)
            }
            if let p { extra(p) }
        } acts: {
            actions(c: c, h: h, p: p, myTurn: myTurn)
        }
        .onAppear {
            if let p = h?.play, p.kind == "rent" { color = (p.colors ?? []).max { ($0.amount ?? 0) < ($1.amount ?? 0) }?.color }
            // 倍率弧上已经选了赌几倍：面板里先选好
            if table.betPreset > 0, (h?.play?.bets ?? []).contains(table.betPreset) { bet = table.betPreset }
            table.betPreset = 0
        }
    }

    private func desc(_ c: CardMeta?) -> String {
        guard let c else { return "" }
        return CardText.describe(c) + (c.value > 0 ? "面值 \(c.value)M。" : "")
    }

    private var opp: String { session.playerName(session.opponent) }

    // 收租 / 讨债 / 生日：颜色、叠翻倍、赌一把
    @ViewBuilder
    private func extra(_ p: PlayOption) -> some View {
        if p.kind == "rent" {
            let cols = p.colors ?? []
            GroupLabel(text: "按哪种颜色收")
            ChipRow {
                ForEach(cols, id: \.color) { k in
                    ChipButton(title: "\(Meta.current.colorName(k.color)) \(k.amount ?? 0)M", dot: k.color, on: k.color == chosenColor(p)) { color = k.color }
                }
            }
            if let maxD = p.maxDoubles, maxD > 0 {
                GroupLabel(text: "叠「租金翻倍」 · 每张占 1 次出牌")
                ChipRow {
                    ForEach(0...maxD, id: \.self) { n in
                        ChipButton(title: n == 0 ? "不叠" : "叠 \(n) 张（×\(1 << n)）", on: doubles == n) { doubles = n }
                    }
                }
            }
            bets(p, amount: rentAmount(p))
            if p.half == true { Text("\(opp) 在吸血：向对方收钱只算一半。").font(.ui(15)).foregroundStyle(Theme.ink2).padding(.top, 10) }
        } else if p.kind == "debtCollector" || p.kind == "birthday" {
            bets(p, amount: p.amount ?? 0)
            if p.half == true { Text("\(opp) 在吸血：向对方收钱只算一半。").font(.ui(15)).foregroundStyle(Theme.ink2).padding(.top, 10) }
        } else if p.kind == "liquidation", let n = p.handCount {
            Text("\(opp) 的 \(n) 张手牌也会全部弃掉。").font(.ui(15)).foregroundStyle(Theme.ink2).padding(.top, 10)
        } else if p.kind == "hugeWin" {
            Text(p.remove.map { $0 > 0 ? "\(opp) 桌上的 \($0) 张地产会全部消失。" : "\(opp) 桌上没有地产。" } ?? "")
                .font(.ui(15)).foregroundStyle(Theme.ink2).padding(.top, 10)
        }
    }

    @ViewBuilder
    private func bets(_ p: PlayOption, amount: Int) -> some View {
        if let b = p.bets, !b.isEmpty {
            GroupLabel(text: "赌一把（本回合一次）· 赢了翻倍，输了落空")
            ChipRow {
                ChipButton(title: "不赌", on: bet == nil) { bet = nil }
                ForEach(b, id: \.self) { m in
                    ChipButton(title: "×\(m)", on: bet == m, gold: true) { bet = m }
                }
            }
        }
    }

    private func chosenColor(_ p: PlayOption) -> String? {
        color ?? (p.colors ?? []).max { ($0.amount ?? 0) < ($1.amount ?? 0) }?.color
    }

    private func rentAmount(_ p: PlayOption) -> Int {
        let base = (p.colors ?? []).first { $0.color == chosenColor(p) }?.amount ?? 0
        return base * (1 << min(doubles, p.maxDoubles ?? 0))
    }

    private func hv(_ p: PlayOption, _ x: Int) -> Int { p.half == true ? (x + 1) / 2 : x }

    @ViewBuilder
    private func actions(c: CardMeta?, h: HandOption?, p: PlayOption?, myTurn: Bool) -> some View {
        let canPlay = myTurn && (session.options?.playsLeft ?? 0) > 0
        if let p, let c {
            switch p.kind {
            case "rent":
                let amt = rentAmount(p)
                let a = GameAction(type: "PLAY_ACTION", cardId: c.id, color: chosenColor(p),
                                   doubles: doubles > 0 ? Array((p.doubleIds ?? []).prefix(doubles)) : nil, bet: bet)
                if let m = bet {
                    Button("赌 ×\(m)：收 \(hv(p, amt * m))M 或落空") { send(a) }.buttonStyle(.gold)
                } else {
                    Button("向\(opp)收 \(hv(p, amt))M") { send(a) }.buttonStyle(.wine)
                }
            case "debtCollector", "birthday":
                let what = p.kind == "birthday" ? "随礼" : "讨"
                if let m = bet {
                    Button("赌 ×\(m)：\(what) \(hv(p, (p.amount ?? 0) * m))M 或落空") { send(GameAction(type: "PLAY_ACTION", cardId: c.id, bet: m)) }.buttonStyle(.gold)
                } else {
                    Button(p.kind == "birthday" ? "打出，\(opp)要随礼 \(hv(p, p.amount ?? 2))M" : "打出，向\(opp)讨 \(hv(p, p.amount ?? 5))M") {
                        send(.action(c.id))
                    }
                    .buttonStyle(.wine)
                }
            case "passGo":
                Button("打出，再摸 2 张") { send(.action(c.id)) }.buttonStyle(.wine)
            case "house", "hotel":
                let sets = (p.setIds ?? []).compactMap { sid in session.view?.players[safe: session.me]?.sets.first { $0.id == sid } }
                if sets.count <= 3 {
                    ForEach(sets) { s in
                        Button("盖在\(Meta.current.colorName(s.color))上") { send(GameAction(type: "PLAY_ACTION", cardId: c.id, setId: s.id)) }.buttonStyle(.wine)
                    }
                } else {
                    Button("在桌上选一组完整地产") { PlayFlow.startTarget(c.id, session: session, table: table) }.buttonStyle(.wine)
                }
            case "slyDeal":
                Button("在桌上选要拿走的地产") { PlayFlow.startTarget(c.id, session: session, table: table) }.buttonStyle(.wine)
            case "forcedDeal":
                Button("在桌上选要交换的地产") { PlayFlow.startTarget(c.id, session: session, table: table) }.buttonStyle(.wine)
            case "dealBreaker", "liquidation":
                let sets = (p.targets ?? []).compactMap { sid in session.view?.players[safe: session.opponent]?.sets.first { $0.id == sid } }
                if sets.count <= 3 {
                    ForEach(sets) { s in
                        Button(p.kind == "dealBreaker" ? "抢走\(Meta.current.colorName(s.color))整套（\(s.cards.count) 张）" : "清算\(Meta.current.colorName(s.color))整套") {
                            send(GameAction(type: "PLAY_ACTION", cardId: c.id, targetSetId: s.id))
                        }
                        .buttonStyle(.wine)
                    }
                } else {
                    Button(p.kind == "dealBreaker" ? "在桌上选要抢的整套" : "在桌上选要清算的整套") { PlayFlow.startTarget(c.id, session: session, table: table) }.buttonStyle(.wine)
                }
            case "bankruptcy":
                Button("打出，拿走\(opp)银行全部 \(p.amount ?? 0)M") { send(.action(c.id)) }.buttonStyle(.wine)
            case "hugeWin":
                Button("打出 Huge Win") { send(.action(c.id)) }.buttonStyle(.wine)
            case "property":
                let cols = p.colors ?? []
                if cols.count == 1 {
                    Button("打出地产") { PlayFlow.play(c.id, session: session, table: table) }.buttonStyle(.wine)
                } else {
                    ForEach(cols, id: \.color) { k in
                        Button("当作\(Meta.current.colorName(k.color))打出") {
                            send(.property(c.id, color: k.color, setId: (k.setIds ?? []).count == 1 ? k.setIds?.first : nil))
                        }
                        .buttonStyle(.wine)
                    }
                }
            default:
                EmptyView()
            }
        }
        if let h, let c, h.bank, canPlay {
            Button("存进银行 \(c.value)M") { send(.bank(c.id)) }.buttonStyle(.web(p == nil ? .primary : .plain))
        }
        if let r = session.options?.respond, r.action != "sale", r.action != "takeover" {
            if c?.action == "justSayNo", r.canJustSayNo == true, (r.jsnIds ?? []).contains(cardId) {
                Button("反对行动") { send(.justSayNo(cardId)) }.buttonStyle(.gold)
            }
            Button("去回应") { table.close(); table.answerHidden = false }.buttonStyle(.wine)
        } else if let d = session.options?.discard {
            Button("去弃牌（\(d.count) 张）") { table.close(); table.answerHidden = false }.buttonStyle(.wine)
        }
    }

    private func send(_ a: GameAction) { PlayFlow.send(a, session: session, table: table) }

    /// 为什么现在打不出 / 什么时候能用（网页端 handNote）
    static func note(_ c: CardMeta?, p: PlayOption?, myTurn: Bool, session: GameSession) -> String {
        guard let c, let v = session.view, let o = session.options else { return "" }
        let opp = session.playerName(session.opponent)
        if let d = o.discard { return "先弃掉 \(d.count) 张手牌。" }
        if let r = o.respond, r.action != "sale", r.action != "takeover" {
            return c.action == "justSayNo" && r.canJustSayNo == true ? "现在就能用：挡下对方这次出牌。" : "对方在等你回应。"
        }
        if !myTurn {
            return v.turn.player == session.me && v.pending?.awaiting == session.opponent ? "等 \(opp) 回应完，就能接着出牌。" : "轮到你时才能出牌。"
        }
        if o.playsLeft == 0 { return "本回合 \(v.rules?.playsPerTurn ?? 3) 次出牌已用完，回合会自动结束。" }
        if c.action == "justSayNo" { return "「反对行动」在对方对你出牌时用。" }
        if c.action == "doubleRent" { return "只能和租金卡一起打出。" }
        if p != nil { return "" }
        if c.isRent { return "你没有这些颜色的地产，收不了租。" }
        switch c.action {
        case "house": return "要有完整套（车站、公用事业除外）才能放房屋。"
        case "hotel": return "要有放了房屋的完整套才能放旅馆。"
        case "dealBreaker", "liquidation": return "对方还没有完整套。"
        case "bankruptcy": return "对方银行是空的，打出去拿不到钱。"
        case "slyDeal", "forcedDeal": return "对方没有能拿的地产（完整套里的拿不了）。"
        default: return ""
        }
    }
}

/// 牌的说明（网页端 cardDesc）
enum CardText {
    static func describe(_ c: CardMeta) -> String {
        let m = Meta.current
        if c.isMoney { return "存进银行，用来付款。" }
        if c.type == "property", let k = m.color(c.color) {
            return "\(k.zh)地产，\(k.size) 张成一套，租金 \(k.rent.map(String.init).joined(separator: " / "))M。"
        }
        if c.isWild {
            if c.any == true { return "可当任意颜色的地产，单独一张也能收租；不能付款。" }
            let cs = c.propertyColors.map { m.colorName($0) }
            return "可当\(cs.first ?? "")或\(cs.last ?? "")地产，自己回合可随时换色。"
        }
        if c.isRent {
            if c.any == true { return "任选一种颜色，向对手收租。" }
            let cs = c.propertyColors.map { m.colorName($0) }
            return "按\(cs.first ?? "")或\(cs.last ?? "")向对手收租。"
        }
        if let a = c.action, let am = m.actions[a] { return am.text + "。" }
        return ""
    }
}

// MARK: - 选目标（狡猾交易、强买强卖、交易破坏者、房屋旅馆、地产颜色）

struct PickSheet: View {
    let session: GameSession
    let table: TableState
    let cardId: Int

    @State private var target: Int?
    @State private var give: Int?
    @State private var setId: Int?

    var body: some View {
        let p = session.options?.hand(cardId)?.play
        let c = Meta.current.card(cardId)
        let opp = session.view?.players[safe: session.opponent]
        let mine = session.view?.players[safe: session.me]
        SheetPage {
            HStack(alignment: .center, spacing: 12) {
                CardView(cardId: cardId, width: 44)
                SheetTitle(title: title(p), sub: sub(p))
            }
            if let p {
                switch p.kind {
                case "slyDeal":
                    GroupLabel(text: "\(session.playerName(session.opponent)) 的地产（整套里的拿不了）")
                    setsPicker(opp?.sets ?? [], allowed: Set(p.targets ?? []), selected: target) { target = $0 }
                case "forcedDeal":
                    GroupLabel(text: "要 \(session.playerName(session.opponent)) 的哪张")
                    setsPicker(opp?.sets ?? [], allowed: Set(p.take ?? []), selected: target) { target = $0 }
                    GroupLabel(text: "拿我的哪张去换")
                    setsPicker(mine?.sets ?? [], allowed: Set(p.give ?? []), selected: give) { give = $0 }
                case "dealBreaker", "liquidation":
                    let ok = Set(p.targets ?? [])
                    wholeSets((opp?.sets ?? []).filter { ok.contains($0.id) })
                case "house", "hotel":
                    let ok = Set(p.setIds ?? [])
                    wholeSets((mine?.sets ?? []).filter { ok.contains($0.id) })
                default:
                    EmptyView()
                }
            }
        } acts: {
            if let p, let c {
                Button(confirmTitle(p)) { confirm(p, c) }
                    .buttonStyle(.wine)
                    .disabled(!ready(p))
            }
            Button("取消") { table.open(.card(cardId)) }.buttonStyle(.mist)
        }
    }

    private func title(_ p: PlayOption?) -> String {
        switch p?.kind {
        case "slyDeal": return "狡猾交易：拿 1 张地产"
        case "forcedDeal": return "强买强卖：一张换一张"
        case "dealBreaker": return "交易破坏者：抢一整套"
        case "liquidation": return "清算：选一整套"
        case "house": return "房屋盖在哪一套"
        case "hotel": return "旅馆盖在哪一套"
        default: return Meta.current.card(cardId)?.zh ?? ""
        }
    }

    private func sub(_ p: PlayOption?) -> String? {
        switch p?.kind {
        case "forcedDeal": return "都不能出自完整的套"
        case "dealBreaker": return "连同房屋和旅馆一起拿走"
        case "liquidation": return "连同房屋旅馆一起清空，并弃掉对方的全部手牌"
        default: return nil
        }
    }

    private func ready(_ p: PlayOption) -> Bool {
        switch p.kind {
        case "forcedDeal": return target != nil && give != nil
        case "dealBreaker", "liquidation", "house", "hotel": return setId != nil
        default: return target != nil
        }
    }

    private func confirmTitle(_ p: PlayOption) -> String {
        let m = Meta.current
        switch p.kind {
        case "slyDeal": return target.flatMap { m.card($0) }.map { "拿走「\($0.zh)」" } ?? "点一张对方的地产"
        case "forcedDeal": return "交换"
        case "dealBreaker": return "抢走这一套"
        case "liquidation": return "清算这一套"
        case "house": return "盖房屋"
        case "hotel": return "盖旅馆"
        default: return "打出"
        }
    }

    private func confirm(_ p: PlayOption, _ c: CardMeta) {
        let a: GameAction
        switch p.kind {
        case "forcedDeal": a = GameAction(type: "PLAY_ACTION", cardId: c.id, targetCardId: target, giveCardId: give)
        case "dealBreaker", "liquidation": a = GameAction(type: "PLAY_ACTION", cardId: c.id, targetSetId: setId)
        case "house", "hotel": a = GameAction(type: "PLAY_ACTION", cardId: c.id, setId: setId)
        default: a = GameAction(type: "PLAY_ACTION", cardId: c.id, targetCardId: target)
        }
        PlayFlow.send(a, session: session, table: table)
    }

    private func setsPicker(_ sets: [PropSet], allowed: Set<Int>, selected: Int?, pick: @escaping (Int) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 16) {
                ForEach(sets) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Circle().fill(Theme.propertyColor(s.color)).frame(width: 10, height: 10)
                            Text("\(Meta.current.colorName(s.color)) \(s.full ? "整套" : "\(s.cards.count)/\(s.size)")").font(.ui(12, .semibold))
                        }
                        HStack(spacing: -22) {
                            ForEach(s.cards, id: \.self) { id in
                                TileCard(cardId: id, width: 60, asColor: s.color, on: selected == id, enabled: allowed.contains(id)) { pick(id) }
                            }
                        }
                    }
                    .opacity(s.cards.contains(where: { allowed.contains($0) }) ? 1 : 0.45)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 4)
        }
    }

    private func wholeSets(_ sets: [PropSet]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 16) {
                ForEach(sets) { s in
                    VStack(spacing: 6) {
                        ZStack(alignment: .top) {
                            ForEach(Array(s.cards.enumerated()), id: \.element) { i, id in
                                CardView(cardId: id, width: 60, asColor: s.color).offset(y: CGFloat(i) * 14)
                            }
                        }
                        .frame(height: 60 / Theme.cardRatio + CGFloat(max(s.cards.count - 1, 0)) * 14, alignment: .top)
                        Text("\(Meta.current.colorName(s.color)) · \(s.rent)M").font(.ui(12, .semibold)).foregroundStyle(Theme.ink2)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 14).strokeBorder(setId == s.id ? Theme.wine : .clear, lineWidth: 2.5))
                    .onTapGesture { Haptics.select(); setId = s.id }
                }
            }
            .padding(.vertical, 12)
        }
    }
}

// MARK: - 银行、调整地产

struct BankSheet: View {
    let session: GameSession
    let seat: Int

    var body: some View {
        let p = session.view?.players[safe: seat]
        SheetPage {
            SheetTitle(title: seat == session.me ? "我的银行" : "\(session.playerName(seat)) 的银行",
                       sub: "共 \(p?.bankTotal ?? 0)M · \(p?.bank.count ?? 0) 张")
            if let bank = p?.bank, !bank.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 12) {
                    ForEach(bank, id: \.self) { CardView(cardId: $0, width: 64) }
                }
                .padding(.vertical, 14)
            }
        } acts: {
            EmptyView()
        }
    }
}

struct MoveSheet: View {
    let session: GameSession
    let table: TableState
    let cardId: Int

    var body: some View {
        let mv = session.options?.moves?.cards.first { $0.cardId == cardId }
        let c = Meta.current.card(cardId)
        SheetPage {
            HStack(alignment: .top, spacing: 16) {
                CardView(cardId: cardId, width: 110, asColor: mv?.color)
                SheetTitle(title: c?.zh ?? "", sub: "自己回合可以随时换色或挪到另一套，不占出牌次数。")
            }
        } acts: {
            if let mv {
                ForEach(Array(mv.targets.enumerated()), id: \.offset) { _, t in
                    if t.auto {
                        Button("改成\(Meta.current.colorName(t.color))") {
                            PlayFlow.send(GameAction(type: "MOVE_CARD", cardId: cardId, color: t.color), session: session, table: table)
                        }
                        .buttonStyle(.wine)
                    }
                    ForEach(t.setIds, id: \.self) { sid in
                        Button("挪到另一套\(Meta.current.colorName(t.color))") {
                            PlayFlow.send(GameAction(type: "MOVE_CARD", cardId: cardId, color: t.color, setId: sid), session: session, table: table)
                        }
                        .buttonStyle(.mist)
                    }
                }
            }
        }
    }
}

// MARK: - 下拉面板（信息条点开）：表情、聊天、设置、弃牌堆、认输、离开

struct DrawerSheet: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    let table: TableState
    @State private var text = ""
    @State private var haptics = Profile.haptics
    @State private var confirmResign = false
    private let emotes = ["👍", "😂", "😮", "😭", "😤", "🎉", "😎", "🤔", "😱", "🙏", "🔥", "💰"]

    var body: some View {
        SheetPage {
            HStack {
                Text("房间 \(session.roomId)").font(.ui(22, .bold))
                Spacer()
                if let s = session.info?.score, s.count == 2 {
                    Text("战绩 \(s[session.me]) : \(s[session.opponent])").font(.num(14, .semibold))
                        .padding(.horizontal, 10).frame(height: 28)
                        .background(Capsule().fill(Theme.mist))
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(emotes, id: \.self) { e in
                    Button {
                        session.emote(e)
                        Haptics.tap()
                        table.close()
                    } label: {
                        Text(e).font(.system(size: 26)).frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.mist))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 14)
            if !session.chat.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(session.chat.suffix(4)) { m in
                        Text("\(m.seat == session.me ? "我" : session.playerName(m.seat))：\(m.text)").font(.ui(14)).foregroundStyle(Theme.ink2)
                    }
                }
                .padding(.top, 12)
            }
            HStack(spacing: 8) {
                TextField("说点什么…", text: $text)
                    .font(.ui(16))
                    .submitLabel(.send)
                    .onSubmit(sendText)
                Button("发送", action: sendText)
                    .buttonStyle(.web(.primary, height: 40, fontSize: 15))
                    .fixedSize()
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.leading, 16)
            .padding(.trailing, 5)
            .frame(height: 50)
            .background(Capsule().fill(Theme.mist))
            .padding(.top, 12)
            Toggle("触感", isOn: $haptics)
                .font(.ui(16))
                .tint(Theme.wine)
                .onChange(of: haptics) { _, v in Profile.haptics = v }
                .padding(.top, 14)
            if let d = session.view?.discard, !d.isEmpty {
                GroupLabel(text: "弃牌堆 \(d.count) 张")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: -10) {
                        ForEach(Array(d.suffix(12).reversed()), id: \.self) { CardView(cardId: $0, width: 52) }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                }
            }
        } acts: {
            HStack {
                if session.options?.canResign == true {
                    LinkButton(title: "认输", color: Theme.wineHi) { confirmResign = true }
                }
                Spacer()
                LinkButton(title: "离开房间") { app.leave() }
            }
        }
        .confirmationDialog("确定认输吗？", isPresented: $confirmResign, titleVisibility: .visible) {
            Button("认输", role: .destructive) { PlayFlow.send(.resign, session: session, table: table) }
        } message: {
            Text("这一局算对方赢")
        }
    }

    private func sendText() {
        session.sendChat(text)
        text = ""
        table.close()
    }
}

// MARK: - 宽屏右栏上面：点开的牌、回合说明

struct CardPreview: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        VStack(spacing: 10) {
            Text(StageText.line(session)).font(.ui(17, .semibold)).foregroundStyle(Theme.ink)
            Text("点一张手牌看看能怎么打").font(.ui(14)).foregroundStyle(Theme.ink2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 选目标：一组里有好几张能选（网页端 set 面板）

/// 在桌上选目标时点了一组、里面不止一张能选：列出这组的牌，点一张就选它
struct SetPickSheet: View {
    let session: GameSession
    let table: TableState
    let seat: Int
    let setId: Int

    var body: some View {
        let s = session.view?.players[safe: seat]?.sets.first { $0.id == setId }
        let t = table.target
        SheetPage {
            SheetTitle(title: t?.prompt ?? "选一张", sub: s.map { "\(seat == session.me ? "我的" : "\(session.playerName(seat)) 的")\(Meta.current.colorName($0.color))：点一张" })
            if let s {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(s.cards, id: \.self) { id in
                            let ok = t?.valid.contains(id) == true && t?.owner == seat
                            TileCard(cardId: id, width: 84, asColor: s.color, on: false, enabled: ok) {
                                table.close()
                                PlayFlow.pickTarget(bySet: false, id: id, owner: seat, session: session, table: table)
                            }
                        }
                    }
                    .padding(.vertical, 14)
                }
            }
        } acts: {
            Button("取消") { table.close() }.buttonStyle(.mist)
        }
    }
}
