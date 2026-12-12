import SwiftUI

/// 轮到我回应时盖在牌桌上的那一层：付款面板、被打行动卡、反对行动对决、加注，以及几种赌场玩法
struct RespondLayer: View {
    let session: GameSession
    let table: TableState
    let respond: Respond

    var body: some View {
        switch respond.action {
        case "auction": CasinoLayer { AuctionView(session: session, respond: respond) }
        case "gift": CasinoLayer { GiftView(session: session, respond: respond) }
        case "sale": CasinoLayer { SaleView(session: session, respond: respond) }
        case "takeover": CasinoLayer { TakeoverView(session: session, respond: respond) }
        case "tycoon": CasinoLayer { TycoonView(session: session, respond: respond) }
        case "raise": CasinoLayer { RaiseView(session: session, respond: respond) }
        default:
            if respond.mustPay == true {
                PanelLayer(onDismiss: nil) { PayPanel(session: session, respond: respond) }
            } else if !(session.view?.pending?.chain ?? []).isEmpty || respond.role == "actor" {
                CasinoLayer { SayNoDuel(session: session, respond: respond) }
            } else {
                AttackedView(session: session, respond: respond)
            }
        }
    }
}

/// 发回应（答完面板自己收起：局面一变 respond 就没了）
@MainActor
enum Answer {
    static func send(_ a: GameAction, _ session: GameSession) {
        Task {
            if await session.act(a) { Haptics.thump() }
        }
    }
}

/// 被针对时的说法
@MainActor
enum PendingText {
    static func verb(_ action: String, session: GameSession) -> String {
        let opp = session.playerName(session.opponent)
        switch action {
        case "rent": return "\(opp) 向你收租"
        case "debtCollector": return "\(opp) 向你讨债"
        case "birthday": return "今天是 \(opp) 的生日"
        case "slyDeal": return "\(opp) 打出了狡猾交易"
        case "forcedDeal": return "\(opp) 要强买强卖"
        case "dealBreaker": return "\(opp) 打出了交易破坏者"
        case "bankruptcy": return "\(opp) 打出了破产"
        case "liquidation": return "\(opp) 打出了清算"
        case "hugeWin": return "\(opp) 打出了 Huge Win"
        default: return "\(opp) 打出了一张行动卡"
        }
    }

    /// 这一下对我做什么
    static func effect(_ p: Pending?, session: GameSession) -> String {
        guard let p else { return "" }
        let m = Meta.current
        func name(_ id: Int?) -> String { id.flatMap { m.card($0)?.zh } ?? "" }
        switch p.action {
        case "slyDeal": return "要拿走你的「\(name(p.targetCardId))」"
        case "forcedDeal": return "要用「\(name(p.giveCardId))」换你的「\(name(p.targetCardId))」"
        case "dealBreaker", "liquidation":
            let set = session.view?.players[safe: session.me]?.sets.first { $0.id == p.targetSetId }
            let what = "整套\(m.colorName(set?.color))"
            return p.action == "dealBreaker" ? "要抢走你\(what)" : "要清空你\(what)，还要弃掉你的全部手牌"
        case "bankruptcy": return "要拿走你银行里的全部资产"
        case "hugeWin": return "你桌上的地产会全部消失"
        case "rent": return "按\(m.colorName(p.color))收 \(money(p.amount ?? 0))"
        default: return p.amount.map { "要付 \(money($0))" } ?? ""
        }
    }
}

// MARK: - 付款（v12 Sheet）

struct PayPanel: View {
    let session: GameSession
    let respond: Respond
    @State private var picked: Set<Int> = []

    var body: some View {
        let payable = respond.payable ?? []
        let me = session.view?.players[safe: session.me]
        let bank = payable.filter { me?.bank.contains($0) == true }
        let table = payable.filter { me?.bank.contains($0) != true }
        let total = Meta.current.total(Array(picked))
        let need = respond.amount ?? 0
        let all = respond.mustPayAll == true
        let ready = all ? picked.count == payable.count : total >= need
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: PendingText.verb(respond.action, session: session),
                        subtitle: all ? "你的钱和地产不够，全部拿去付" : PendingText.effect(session.view?.pending, session: session),
                        trailing: AnyView(ClockLabel(session: session)))
            HStack(alignment: .firstTextBaseline) {
                Text("已选").font(.ui(14, .black))
                Text(money(total)).font(.num(24))
                Text("/ \(money(need))").font(.ui(14, .bold)).foregroundStyle(Theme.navy.opacity(0.55))
                Spacer()
                Text(total == need ? "刚好够" : total > need ? "多付 \(money(total - need))，不找零" : "还差 \(money(need - total))")
                    .font(.ui(13, .black))
                    .foregroundStyle(total >= need ? Theme.mint : Theme.danger)
            }
            .padding(.top, 16)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.navy.opacity(0.1))
                    Capsule().fill(Theme.gold).frame(width: need > 0 ? g.size.width * min(1, CGFloat(total) / CGFloat(need)) : g.size.width)
                }
            }
            .frame(height: 10)
            .padding(.top, 8)
            .animation(.snappy, value: total)
            if !bank.isEmpty {
                SectionLabel(text: "银行里的钱").padding(.top, 16)
                cards(bank, me: me)
            }
            if !table.isEmpty {
                SectionLabel(text: bank.isEmpty ? "桌上的地产" : "桌上的地产 · 钱不够时才用").padding(.top, 6)
                cards(table, me: me)
            }
            HStack(spacing: 12) {
                if respond.canJustSayNo == true, let jsn = respond.jsnIds?.first {
                    Button("反对行动") { Answer.send(.justSayNo(jsn), session) }
                        .buttonStyle(.chunky(.special, height: 56))
                        .frame(width: 140)
                }
                Button("付 \(money(total))") { Answer.send(.pay(Array(picked)), session) }
                    .buttonStyle(.chunky(.primary, height: 56))
                    .disabled(!ready || session.busy)
            }
            .padding(.top, 14)
        }
        .onAppear { picked = Set(respond.suggested ?? []) }
        .onChange(of: respond.pendingId) { _, _ in picked = Set(respond.suggested ?? []) }
    }

    private func cards(_ ids: [Int], me: PlayerView?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ids, id: \.self) { id in
                    let col = me?.sets.first { $0.cards.contains(id) }?.color
                    PickCard(cardId: id, width: 64, asColor: col, selected: picked.contains(id)) {
                        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
                    }
                }
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 4)
        }
    }
}

// MARK: - 被打行动卡（v12 Respond）

struct AttackedView: View {
    let session: GameSession
    let respond: Respond
    @State private var slam = false

    var body: some View {
        let p = session.view?.pending
        ZStack {
            Color(hex: 0x0c0a28).opacity(0.82).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Avatar(name: session.playerName(session.opponent), seat: session.opponent, size: 28)
                    Text("\(session.playerName(session.opponent)) 打出了").font(.ui(15, .black)).foregroundStyle(.white)
                }
                .padding(.top, 16)
                if let id = p?.cardId {
                    CardView(cardId: id, width: 156)
                        .scaleEffect(slam ? 1 : 1.6)
                        .rotationEffect(.degrees(slam ? -4 : 10))
                        .opacity(slam ? 1 : 0)
                        .shadow(color: .black.opacity(0.5), radius: 20, y: 22)
                        .padding(.top, 18)
                }
                HStack(spacing: 14) {
                    if let t = p?.targetCardId {
                        CardView(cardId: t, width: 52)
                            .overlay { Image(systemName: "xmark").font(.system(size: 36, weight: .heavy)).foregroundStyle(Theme.danger) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(PendingText.effect(p, session: session)).font(.ui(18, .black))
                        Text(respond.canJustSayNo == true ? "可以用「反对行动」挡下来" : "手里没有「反对行动」，只能接受")
                            .font(.ui(13, .bold)).foregroundStyle(Theme.navy.opacity(0.65))
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.navy)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.paper))
                .padding(.top, 28)
                HStack(spacing: 8) {
                    ClockLabel(session: session)
                    Text("不回应会自动接受").font(.ui(13, .bold)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 14)
                Spacer()
                VStack(spacing: 12) {
                    if respond.canJustSayNo == true, let jsn = respond.jsnIds?.first {
                        Button {
                            Answer.send(.justSayNo(jsn), session)
                        } label: {
                            HStack(spacing: 6) {
                                Text("反对行动！")
                                Text("你有 \(respond.jsnIds?.count ?? 1) 张").font(.ui(13, .bold)).opacity(0.85)
                            }
                        }
                        .buttonStyle(.chunky(.special, height: 62))
                    }
                    Button(respond.canJustSayNo == true ? "算了，让他拿走" : "接受") { Answer.send(.accept, session) }
                        .buttonStyle(.chunky(.secondary, height: 56))
                }
                .disabled(session.busy)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
        }
        .onAppear {
            Haptics.warning()
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { slam = true }
        }
    }
}

// MARK: - 夜场底子

/// 夜场（赌场玩法、对决）：紫色底，盖住整张牌桌
struct CasinoLayer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            NightBackground()
            content()
                .padding(.horizontal, 24)
                .frame(maxWidth: 520)
        }
        .foregroundStyle(.white)
    }
}

// MARK: - 反对行动对决（v12 SayNo）

struct SayNoDuel: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        let p = session.view?.pending
        let chain = p?.chain ?? []
        VStack(spacing: 0) {
            PageTitle(title: "反对行动 对决", subtitle: "单数层挡下，双数层生效 · 现在轮到你").padding(.top, 24)
            ZStack {
                if let id = p?.cardId {
                    CardView(cardId: id, width: 120).rotationEffect(.degrees(-8)).offset(x: -CGFloat(chain.count) * 40)
                }
                ForEach(Array(chain.enumerated()), id: \.offset) { i, link in
                    if let c = link.cardId {
                        CardView(cardId: c, width: 120)
                            .rotationEffect(.degrees(Double(i + 1) * 6))
                            .offset(x: CGFloat(i + 1) * 80 - CGFloat(chain.count) * 40, y: CGFloat(i + 1) * 12)
                    }
                }
            }
            .frame(height: 230)
            .padding(.top, 20)
            VStack(alignment: .leading, spacing: 10) {
                line(seat: p?.actor ?? session.opponent, text: "\(Meta.current.card(p?.cardId ?? -1)?.zh ?? "行动卡")", note: PendingText.effect(p, session: session))
                ForEach(Array(chain.enumerated()), id: \.offset) { i, link in
                    line(seat: link.player, text: i == 0 ? "反对！" : "反对你的反对！", note: i % 2 == 0 ? "挡下" : "又生效了")
                }
            }
            .padding(.top, 18)
            Spacer()
            VStack(spacing: 10) {
                if respond.canJustSayNo == true, let jsn = respond.jsnIds?.first {
                    Button {
                        Answer.send(.justSayNo(jsn), session)
                    } label: {
                        HStack(spacing: 6) {
                            Text("再反对一次")
                            Text("还剩 \(respond.jsnIds?.count ?? 1) 张").font(.ui(13, .bold)).opacity(0.85)
                        }
                    }
                    .buttonStyle(.chunky(.special, height: 60))
                }
                Button("算了，接受") { Answer.send(.accept, session) }
                    .font(.ui(16, .heavy))
                    .frame(minHeight: 48)
            }
            .disabled(session.busy)
            .padding(.bottom, 12)
        }
    }

    private func line(seat: Int, text: String, note: String) -> some View {
        HStack(spacing: 10) {
            Avatar(name: session.playerName(seat), seat: seat, size: 26)
            Text("\(seat == session.me ? "你" : session.playerName(seat))：\(text)").font(.ui(14, .black))
            Spacer()
            Text(note).font(.ui(12, .bold)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - 加注

struct RaiseView: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Text("×\(respond.stake ?? 2)").font(.num(96)).foregroundStyle(Theme.goldLight)
                .shadow(color: Theme.gold.opacity(0.6), radius: 24)
            PageTitle(title: "\(session.playerName(session.opponent)) 要加注", subtitle: "本局从 ×\(respond.from ?? 1) 翻到 ×\(respond.stake ?? 2)。不跟就直接认输这一局（按 ×\(respond.from ?? 1) 算）")
                .padding(.top, 12)
            Spacer()
            VStack(spacing: 12) {
                Button("跟！本局 ×\(respond.stake ?? 2)") { Answer.send(.accept, session) }
                    .buttonStyle(.chunky(.primary, height: 60))
                if respond.canFold == true {
                    Button("不跟，认输这一局") { Answer.send(.fold, session) }
                        .buttonStyle(.chunky(.secondary, height: 54))
                }
            }
            .disabled(session.busy)
            .padding(.bottom, 12)
        }
    }
}

// MARK: - 弃牌（v12 Discard）

struct DiscardPanel: View {
    let session: GameSession
    let count: Int
    @State private var picked: Set<Int> = []

    var body: some View {
        let hand = HandOrder.sorted(session.view?.players[safe: session.me]?.hand ?? [])
        let limit = session.view?.rules?.handLimit ?? 7
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: "手牌 \(hand.count) 张，弃到 \(limit) 张", subtitle: "选 \(count) 张扔掉", trailing: AnyView(ClockLabel(session: session)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 16) {
                ForEach(hand, id: \.self) { id in
                    PickCard(cardId: id, width: 60, selected: picked.contains(id), mark: "xmark", markColor: Theme.danger) {
                        if picked.contains(id) { picked.remove(id) } else if picked.count < count { picked.insert(id) }
                    }
                }
            }
            .padding(.top, 22)
            Text(hintText).font(.ui(13, .bold)).foregroundStyle(Theme.navy.opacity(0.6)).frame(maxWidth: .infinity).padding(.top, 12)
            Button("扔掉 \(picked.count) 张") { Answer.send(.discard(Array(picked)), session) }
                .buttonStyle(.chunky(.primary, height: 56))
                .disabled(picked.count != count || session.busy)
                .padding(.top, 14)
        }
        .onAppear { picked = Set((session.discardHint ?? []).prefix(count)) }
    }

    private var hintText: String {
        let hint = session.discardHint ?? []
        guard !hint.isEmpty else { return "超时会自动按建议弃" }
        let names = hint.compactMap { Meta.current.card($0)?.zh }
        return "建议扔「\(names.joined(separator: "」「"))」 · 超时会自动按建议弃"
    }
}
