import SwiftUI
import DealCore

/// 回应面板（网页端 respond）：付款、被针对（接受 / 反对行动）、反对行动被挡回、加注；夜场玩法各有自己的面板
struct RespondSheet: View {
    let session: GameSession
    let table: TableState
    let respond: Respond

    var body: some View {
        switch respond.action {
        case "auction": AuctionSheet(session: session, respond: respond)
        case "gift": GiftSheet(session: session, respond: respond)
        case "sale": SaleSheet(session: session, respond: respond)
        case "takeover": TakeoverSheet(session: session, respond: respond)
        case "tycoon": TycoonSheet(session: session, respond: respond)
        case "raise": raise
        default:
            if respond.role == "actor" { countered } else if respond.mustPay == true { PaySheet(session: session, respond: respond) } else { attacked }
        }
    }

    private var pd: Pending? { session.view?.pending }
    private var actor: String { session.playerName(pd?.actor ?? session.opponent) }

    private var jsn: some View {
        Group {
            if respond.canJustSayNo == true, let id = respond.jsnIds?.first {
                Button("反对行动") { Answer.send(.justSayNo(id), session) }.buttonStyle(.gold)
            }
        }
    }

    /// 加注
    private var raise: some View {
        SheetPage {
            SheetTitle(title: "\(actor) 要求加注到 ×\(respond.stake ?? 2)",
                       sub: "跟注：赢家得 \(respond.stake ?? 2) 分，之后只有你能再加注。\n弃牌：直接输，\(actor) 得 \(respond.from ?? 1) 分。")
            ScoreLine(session: session).padding(.top, 14)
        } acts: {
            HStack(spacing: 10) {
                Button("弃牌") { Answer.send(.fold, session) }.buttonStyle(.mist)
                Button("跟注") { Answer.send(.accept, session) }.buttonStyle(.wine)
            }
        }
    }

    /// 我的行动卡被对方的反对行动挡下了
    private var countered: some View {
        SheetPage {
            SheetTitle(title: "\(session.playerName(pd?.target ?? session.opponent)) 打出了「反对行动」",
                       sub: "你的「\(PendingText.actionName(pd))」被挡下了。" + (respond.canJustSayNo == true ? "再打一张「反对行动」可让它生效。" : "你没有「反对行动」，只能作罢。"))
        } acts: {
            HStack(spacing: 10) {
                jsn
                Button(respond.canJustSayNo == true ? "作罢" : "好的") { Answer.send(.accept, session) }
                    .buttonStyle(.web(respond.canJustSayNo == true ? .plain : .primary))
            }
        }
    }

    /// 被针对（不用付钱的那几种）：说清楚要拿走什么，接受或反对
    private var attacked: some View {
        let me = session.view?.players[safe: session.me]
        return SheetPage {
            SheetTitle(title: PendingText.what(pd, session: session))
            if (pd?.chain?.count ?? 0) >= 2 {
                Text("\(actor) 又打出「反对行动」，挡回了你的「反对行动」。").font(.ui(15)).foregroundStyle(Theme.ink2).padding(.top, 6)
            }
            Group {
                switch pd?.action ?? "" {
                case "forcedDeal":
                    HStack(spacing: 14) {
                        if let g = pd?.giveCardId { CardView(cardId: g, width: 92) }
                        Image(systemName: "arrow.left.arrow.right").foregroundStyle(Theme.ink3)
                        if let t = pd?.targetCardId { CardView(cardId: t, width: 92, asColor: pd?.color) }
                    }
                case "slyDeal":
                    if let t = pd?.targetCardId { CardView(cardId: t, width: 92, asColor: pd?.color) }
                case "bankruptcy":
                    VStack(alignment: .leading, spacing: 10) {
                        Text("你的银行里有 \(me?.bank.count ?? 0) 张牌，共 \(me?.bankTotal ?? 0)M，会全部归对方。").font(.ui(15)).foregroundStyle(Theme.ink2)
                        cardsRow(me?.bank ?? [], color: nil)
                    }
                case "hugeWin":
                    if let sets = me?.sets, !sets.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("你桌上这些地产会全部消失。").font(.ui(15)).foregroundStyle(Theme.ink2)
                            cardsRow(sets.flatMap(\.cards), color: nil)
                        }
                    } else {
                        Text("你桌上没有地产，不受影响。").font(.ui(15)).foregroundStyle(Theme.ink2)
                    }
                default:
                    if let s = me?.sets.first(where: { $0.id == pd?.targetSetId }) {
                        VStack(alignment: .leading, spacing: 10) {
                            if pd?.action == "liquidation" {
                                Text("这一整套会进弃牌堆，你手里的牌也会全部弃掉。").font(.ui(15)).foregroundStyle(Theme.ink2)
                            }
                            cardsRow(s.cards + [s.house, s.hotel].compactMap { $0 }, color: s.color)
                        }
                    }
                }
            }
            .padding(.top, 14)
            AnswerClock(session: session, what: "自动接受").padding(.top, 12)
        } acts: {
            HStack(spacing: 10) {
                jsn
                Button(respond.canJustSayNo == true ? "接受" : "只能接受") { Answer.send(.accept, session) }
                    .buttonStyle(.web(respond.canJustSayNo == true ? .plain : .primary))
            }
        }
    }

    private func cardsRow(_ ids: [Int], color: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ids, id: \.self) { CardView(cardId: $0, width: 64, asColor: color) }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }
}

/// 发回应
@MainActor
enum Answer {
    static func send(_ a: GameAction, _ session: GameSession) {
        Task {
            if await session.act(a) { Haptics.thump() }
        }
    }
}

/// 回应的说法（网页端 pendingText / actionName）
@MainActor
enum PendingText {
    static func actionName(_ pd: Pending?) -> String {
        guard let pd else { return "" }
        if pd.action == "raise" { return "加注" }
        if pd.action == "rent" { return "收租" }
        return Meta.current.actions[pd.action]?.zh ?? pd.action
    }

    static func what(_ pd: Pending?, session: GameSession) -> String {
        guard let pd else { return "" }
        let m = Meta.current
        let actor = session.playerName(pd.actor ?? session.opponent)
        let bet = (pd.bet ?? 0) > 1 ? "（赌赢 ×\(pd.bet!)）" : ""
        func name(_ id: Int?) -> String { id.flatMap { m.card($0)?.zh } ?? "" }
        switch pd.action {
        case "rent": return "\(actor) 按\(m.colorName(pd.color))向你收租 \(pd.amount ?? 0)M\(bet)"
        case "debtCollector": return "\(actor) 向你讨债 \(pd.amount ?? 0)M\(bet)"
        case "birthday": return "\(actor) 过生日，你要随礼 \(pd.amount ?? 0)M\(bet)"
        case "slyDeal": return "\(actor) 要拿走你的「\(name(pd.targetCardId))」"
        case "forcedDeal": return "\(actor) 要用「\(name(pd.giveCardId))」换你的「\(name(pd.targetCardId))」"
        case "dealBreaker": return "\(actor) 要抢走你整套\(m.colorName(pd.color))"
        case "bankruptcy": return "\(actor) 打出「破产」，要拿走你全部银行 \(pd.amount ?? 0)M"
        case "liquidation": return "\(actor) 打出「清算」，要清算你整套\(m.colorName(pd.color))"
        case "hugeWin": return "\(actor) 打出「Huge Win」，你桌上的地产要全部消失"
        default: return "\(actor) 对你出了牌"
        }
    }
}

/// 面板里的倒计时（网页端 sheetClockHTML）：「还剩 18 秒，到时自动接受」
struct AnswerClock: View {
    let session: GameSession
    let what: String

    var body: some View {
        if let end = session.clockDeadline, session.clock?.seat == session.me {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, Int(end.timeIntervalSince(ctx.date).rounded(.up)))
                HStack(spacing: 6) {
                    Image(systemName: "timer").font(.system(size: 13, weight: .semibold))
                    Text("还剩 \(left) 秒，到时\(what)").font(.ui(13))
                }
                .foregroundStyle(left <= 5 ? Theme.wineHi : Theme.ink2)
            }
        }
    }
}

/// 本房间比分：我 1 : 1 小林
struct ScoreLine: View {
    let session: GameSession

    var body: some View {
        if let s = session.info?.score, s.count == 2 {
            HStack(spacing: 14) {
                Text(session.playerName(session.me) == "我" ? "我" : session.playerName(session.me)).font(.ui(16, .semibold))
                Text("\(s[session.me])").font(.num(40, .bold))
                Text(":").font(.ui(20)).foregroundStyle(Theme.ink3)
                Text("\(s[session.opponent])").font(.num(40, .bold))
                Text(session.playerName(session.opponent)).font(.ui(16, .semibold))
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 付款

struct PaySheet: View {
    let session: GameSession
    let respond: Respond
    @State private var picked: Set<Int> = []

    var body: some View {
        let me = session.view?.players[safe: session.me]
        let payable = respond.payable ?? []
        let lock = respond.mustPayAll == true
        let bank = payable.filter { me?.bank.contains($0) == true }
        let props = payable.filter { id in me?.sets.contains { $0.cards.contains(id) } == true }
        let blds = payable.filter { !bank.contains($0) && !props.contains($0) }
        let sum = Meta.current.total(payable.filter { picked.contains($0) })
        let total = Meta.current.total(payable)
        let need = respond.amount ?? 0
        let enough = lock || sum >= need
        SheetPage {
            SheetTitle(title: PendingText.what(session.view?.pending, session: session),
                       sub: payable.isEmpty ? "你没有能付的牌，不用付。" : lock ? nil : "已选好最划算的组合，可以自己改。")
            if !bank.isEmpty { group("银行", bank, me: me, lock: lock) }
            ForEach((me?.sets ?? []).filter { s in s.cards.contains { props.contains($0) } }.sorted { !$0.full && $1.full }) { s in
                group("\(Meta.current.colorName(s.color)) \(s.cards.count)/\(s.size)\(s.full ? " · 已成套，给出一张就拆套" : "")",
                      s.cards.filter { props.contains($0) }, me: me, lock: lock)
            }
            if !blds.isEmpty { group("建筑", blds, me: me, lock: lock) }
        } acts: {
            AnswerClock(session: session, what: "自动按建议付款")
            if !payable.isEmpty {
                HStack {
                    if lock {
                        Text("桌上只有 ") + Text("\(total)M").font(.num(20, .bold)) + Text("，要全部付出")
                    } else {
                        Text("已选 ") + Text("\(sum)M").font(.num(20, .bold)).foregroundColor(enough ? Theme.ink : Theme.wine) + Text(" / 要付 \(need)M")
                    }
                    Spacer()
                    if !lock && sum > need { Text("多付 \(sum - need)M 不找零").font(.ui(13)).foregroundStyle(Theme.ink2) }
                }
                .font(.ui(15))
                .padding(.top, 2)
            }
            HStack(spacing: 10) {
                if respond.canJustSayNo == true, let id = respond.jsnIds?.first {
                    Button("反对行动") { Answer.send(.justSayNo(id), session) }.buttonStyle(.gold)
                }
                if payable.isEmpty {
                    Button("好的") { Answer.send(.pay([]), session) }.buttonStyle(.wine)
                } else {
                    Button(lock ? "全部付出" : "付 \(sum)M") { Answer.send(.pay(lock ? payable : Array(picked)), session) }
                        .buttonStyle(.wine)
                        .disabled(!enough || session.busy)
                }
            }
        }
        .onAppear { picked = Set(respond.suggested ?? []) }
        .onChange(of: respond.pendingId) { _, _ in picked = Set(respond.suggested ?? []) }
    }

    @ViewBuilder
    private func group(_ title: String, _ ids: [Int], me: PlayerView?, lock: Bool) -> some View {
        GroupLabel(text: title)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 14) {
            ForEach(ids, id: \.self) { id in
                let color = me?.sets.first { $0.cards.contains(id) }?.color
                TileCard(cardId: id, width: 64, asColor: color, on: lock || picked.contains(id), enabled: !lock) {
                    if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
                }
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - 弃牌

struct DiscardSheet: View {
    let session: GameSession
    let count: Int
    @State private var picked: Set<Int> = []

    var body: some View {
        let hand = HandOrder.sorted(session.view?.players[safe: session.me]?.hand ?? [])
        let k = picked.filter { hand.contains($0) }.count
        let value = Meta.current.total(Array(picked))
        SheetPage {
            SheetTitle(title: "手牌太多了", sub: "手牌最多留 \(session.view?.rules?.handLimit ?? 7) 张，选 \(count) 张弃掉。已按价值帮你选好。")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 14) {
                ForEach(hand, id: \.self) { id in
                    TileCard(cardId: id, width: 64, on: picked.contains(id)) {
                        if picked.contains(id) { picked.remove(id) } else if picked.count < count { picked.insert(id) }
                    }
                }
            }
            .padding(.top, 16)
        } acts: {
            AnswerClock(session: session, what: "按建议弃牌")
            HStack {
                Text("已选 ") + Text("\(k)").font(.num(20, .bold)).foregroundColor(k == count ? Theme.ink : Theme.wine) + Text(" / \(count) 张")
                Spacer()
            }
            .font(.ui(15))
            Button {
                Answer.send(.discard(Array(picked)), session)
            } label: {
                HStack(spacing: 8) {
                    Text("弃掉 \(count) 张")
                    if value > 0 { Text("\(value)M").font(.ui(12, .semibold)).opacity(0.85) }
                }
            }
            .buttonStyle(.wine)
            .disabled(k != count || session.busy)
        }
        .onAppear { picked = Set((session.discardHint ?? []).prefix(count)) }
    }
}

// MARK: - 夜场玩法（白色面板版本：大图 + 说明 + 选项）

/// 面板顶上的大图（网页端 .hero-art：132 见方）
struct HeroArt: View {
    let name: String
    var body: some View {
        ArtImage(name: name, size: 132).frame(maxWidth: .infinity)
    }
}

struct AuctionSheet: View {
    let session: GameSession
    let respond: Respond
    @State private var picked: Set<Int> = []

    var body: some View {
        let bank = respond.bank ?? []
        let sum = Meta.current.total(Array(picked))
        let opp = session.playerName(session.opponent)
        SheetPage {
            HeroArt(name: "auction")
            SheetTitle(title: "秘密竞价：\(Meta.current.colorName(respond.color))",
                       sub: "你们都有整套\(Meta.current.colorName(respond.color))。从银行挑牌暗标出价，出价高的毁掉对方那套；出的钱都进弃牌堆。" +
                            (respond.oppBid == true ? "\(opp) 已经出好价了。" : "\(opp) 还在想。"))
            if bank.isEmpty {
                Text("你的银行是空的，只能出 0。").font(.ui(15)).foregroundStyle(Theme.ink2).padding(.top, 10)
            } else {
                GroupLabel(text: "银行")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 14) {
                    ForEach(bank, id: \.self) { id in
                        TileCard(cardId: id, width: 64, on: picked.contains(id)) {
                            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
                        }
                    }
                }
            }
        } acts: {
            AnswerClock(session: session, what: "出价 0")
            Button(picked.isEmpty ? "不出价（0M）" : "封好出价 \(sum)M") {
                Answer.send(GameAction(type: "BID", cardIds: Array(picked)), session)
            }
            .buttonStyle(.gold)
            .disabled(session.busy)
        }
    }
}

struct SaleSheet: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        let lo = respond.min ?? 1
        let hi = respond.max ?? 0
        let leader = respond.leader.map { $0 == session.me ? "你" : session.playerName($0) }
        SheetPage {
            HeroArt(name: "sale")
            SheetTitle(title: "拍卖：\(Meta.current.colorName(respond.color))地产",
                       sub: leader.map { "现在 \($0) 出价 \(respond.price ?? 0)M。几秒没人加价就成交。" } ?? "起拍 0M，几秒没人出价就流拍。")
            if let id = respond.cardId {
                HStack { Spacer(); CardView(cardId: id, width: 110, asColor: respond.color); Spacer() }.padding(.top, 12)
            }
            Text("你的银行 \(session.view?.players[safe: session.me]?.bankTotal ?? 0)M").font(.ui(13)).foregroundStyle(Theme.ink2).padding(.top, 10)
        } acts: {
            AnswerClock(session: session, what: "成交")
            if respond.canBid == true {
                HStack(spacing: 10) {
                    Button("出 \(lo)M") { Answer.send(GameAction(type: "SALE_BID", amount: lo), session) }.buttonStyle(.gold)
                    if lo + 1 <= hi { Button("出 \(lo + 1)M") { Answer.send(GameAction(type: "SALE_BID", amount: lo + 1), session) }.buttonStyle(.mist) }
                    if lo + 4 <= hi { Button("出 \(lo + 4)M") { Answer.send(GameAction(type: "SALE_BID", amount: lo + 4), session) }.buttonStyle(.mist) }
                }
                .disabled(session.busy)
            } else {
                Text("银行里的钱不够加价了").font(.ui(15)).foregroundStyle(Theme.ink2)
            }
        }
    }
}

struct GiftSheet: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        SheetPage {
            HeroArt(name: "gift")
            SheetTitle(title: "赌场礼赠", sub: "礼盒里可能是好东西，也可能是炸弹。自己打开，或者送给 \(session.playerName(session.opponent))。")
        } acts: {
            AnswerClock(session: session, what: "自动打开")
            HStack(spacing: 10) {
                Button("送给对方") { Answer.send(GameAction(type: "GIFT", give: true), session) }.buttonStyle(.mist)
                Button("自己打开") { Answer.send(GameAction(type: "GIFT", give: false), session) }.buttonStyle(.gold)
            }
            .disabled(session.busy)
        }
    }
}

struct TycoonSheet: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        SheetPage {
            HeroArt(name: "tycoon")
            SheetTitle(title: "贪婪大亨：吸血还是套现", sub: "二选一，每局一次。你桌上的地产值 \(respond.propValue ?? 0)M。")
        } acts: {
            Button {
                Answer.send(GameAction(type: "TYCOON", vampire: false), session)
            } label: {
                VStack(spacing: 2) {
                    Text("套现 \(respond.cash ?? 0)M")
                    Text("按地产价值的 \(respond.pct.map { $0 == 50 ? "一半" : "\($0)%" } ?? "一半") 从牌堆里凑钱").font(.ui(13, .medium)).opacity(0.85)
                }
            }
            .buttonStyle(.web(.gold, height: 64))
            Button {
                Answer.send(GameAction(type: "TYCOON", vampire: true), session)
            } label: {
                VStack(spacing: 2) {
                    Text("吸血")
                    Text("本局之后对方每存 \(respond.step ?? 3)M，你白拿 1M").font(.ui(13, .medium)).opacity(0.85)
                }
            }
            .buttonStyle(.web(.alert, height: 64))
        }
    }
}

struct TakeoverSheet: View {
    let session: GameSession
    let respond: Respond
    @State private var pick = "red"
    @State private var number: Int?
    @State private var wager = 1

    var body: some View {
        let lo = respond.min ?? 1
        let hi = max(lo, respond.max ?? lo)
        SheetPage {
            HeroArt(name: "takeover")
            SheetTitle(title: "恶意收购 · 轮盘赌",
                       sub: "筹码 \(respond.chips ?? 0) · 第 \((respond.spins ?? 0) + 1) / \(respond.maxSpins ?? 3) 局。红 / 黑 / 单 / 双中了翻倍；数字中了 ×\(respond.mult ?? 5)。")
            GroupLabel(text: "押什么")
            ChipRow {
                ForEach(respond.picks ?? ["red", "black", "odd", "even"], id: \.self) { p in
                    ChipButton(title: label(p), on: number == nil && pick == p) { pick = p; number = nil }
                }
            }
            if let nums = respond.numbers, !nums.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(nums, id: \.self) { n in
                            ChipButton(title: "\(n)", on: number == n, gold: true) { number = n }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            GroupLabel(text: "押多少（\(lo)–\(hi)）")
            Stepper(value: $wager, in: lo...hi) {
                Text("\(wager) 个筹码").font(.num(17, .semibold))
            }
        } acts: {
            AnswerClock(session: session, what: "按最少押红色转")
            HStack(spacing: 10) {
                if respond.canCashOut == true {
                    Button("带着筹码离开") { Answer.send(GameAction(type: "CASH_OUT"), session) }.buttonStyle(.mist)
                }
                Button("转一次") {
                    let p: JSONValue = number.map { JSONValue.number(Double($0)) } ?? JSONValue.string(pick)
                    Answer.send(GameAction(type: "SPIN", pick: p, wager: min(max(wager, lo), hi)), session)
                }
                .buttonStyle(.gold)
            }
            .disabled(session.busy)
        }
        .onAppear { wager = lo }
    }

    private func label(_ p: String) -> String {
        switch p {
        case "red": return "红"
        case "black": return "黑"
        case "odd": return "单"
        case "even": return "双"
        default: return p
        }
    }
}
