import SwiftUI
import DealCore

// 夜场玩法的回应（v12 Auction / Sale / Gift / Takeover / Tycoon）。第一期先做能玩的版本，揭晓的大场面第二期补。

/// 秘密竞价：你们都有整套某色，从银行里挑牌暗标，出价高的毁掉对方那套
struct AuctionView: View {
    let session: GameSession
    let respond: Respond
    @State private var picked: Set<Int> = []

    var body: some View {
        let bank = respond.bank ?? []
        let total = Meta.current.total(Array(picked))
        let me = session.view?.players[safe: session.me]
        let opp = session.view?.players[safe: session.opponent]
        VStack(spacing: 0) {
            PageTitle(title: "秘密竞价", subtitle: "你们都有整套\(Meta.current.colorName(respond.color))，出价高的毁掉对方那套").padding(.top, 20)
            HStack(alignment: .bottom, spacing: 30) {
                if let s = opp?.sets.first(where: { $0.id == respond.oppSetId }) { labeled(SetStack(set: s, cardWidth: 54), session.playerName(session.opponent)) }
                Text("VS").font(.num(34)).foregroundStyle(Theme.goldLight)
                if let s = me?.sets.first(where: { $0.id == respond.mySetId }) { labeled(SetStack(set: s, cardWidth: 54), "你") }
            }
            .padding(.top, 20)
            Text(respond.oppBid == true ? "\(session.playerName(session.opponent)) 已经封好出价（金额看不到）" : "\(session.playerName(session.opponent)) 还在想")
                .font(.ui(14, .black))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.1)))
                .padding(.top, 18)
            Text("从你的银行挑牌出价").font(.ui(13, .heavy)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(bank, id: \.self) { id in
                        PickCard(cardId: id, width: 70, selected: picked.contains(id)) {
                            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
                        }
                    }
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 4)
            }
            Spacer()
            Button(picked.isEmpty ? "不出价（出 $0）" : "封好出价 \(money(total))") {
                Answer.send(GameAction(type: "BID", cardIds: Array(picked)), session)
            }
            .buttonStyle(.chunky(.primary, height: 58))
            .disabled(session.busy)
            .padding(.bottom, 12)
        }
    }

    private func labeled(_ v: some View, _ name: String) -> some View {
        VStack(spacing: 6) { v; Text(name).font(.ui(12, .bold)).foregroundStyle(Theme.muted) }
    }
}

/// 拍卖（公开叫价）：从牌堆拿出一张地产公开拍，几秒没人加价就成交
struct SaleView: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        let minBid = respond.min ?? 1
        let maxBid = respond.max ?? 0
        VStack(spacing: 0) {
            PageTitle(title: "拍卖", subtitle: "你们都有\(Meta.current.colorName(respond.color)) · 从牌堆拿出 1 张公开拍卖").padding(.top, 20)
            ZStack {
                Glow(color: Color(hex: 0xffecaa).opacity(0.25), size: 280)
                if let id = respond.cardId {
                    CardView(cardId: id, width: 120, asColor: respond.color)
                        .phaseAnimator([false, true]) { v, up in v.offset(y: up ? -6 : 6) } animation: { _ in .easeInOut(duration: 1.6) }
                }
            }
            .frame(height: 220)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(respond.leader.map { "当前最高 · \($0 == session.me ? "你" : session.playerName($0))" } ?? "起拍价").font(.ui(13, .bold)).foregroundStyle(Theme.muted)
                    Text(money(respond.price ?? 0)).font(.num(40)).foregroundStyle(Theme.goldLight)
                }
                Spacer()
                ClockLabel(session: session)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.1)))
            Text("你的银行 \(money(session.view?.players[safe: session.me]?.bankTotal ?? 0)) · 没人加价就成交")
                .font(.ui(13, .bold)).foregroundStyle(Theme.muted).padding(.top, 12)
            Spacer()
            if respond.canBid == true {
                HStack(spacing: 12) {
                    Button("加 1M · 出 \(money(minBid))") { Answer.send(GameAction(type: "SALE_BID", amount: minBid), session) }
                        .buttonStyle(.chunky(.primary, height: 58))
                    if minBid + 4 <= maxBid {
                        Button("加 5M") { Answer.send(GameAction(type: "SALE_BID", amount: minBid + 4), session) }
                            .buttonStyle(.chunky(.secondary, height: 58))
                            .frame(width: 120)
                    }
                }
                .disabled(session.busy)
                .padding(.bottom, 12)
            } else {
                Text("银行里的钱不够加价了").font(.ui(15, .black)).frame(minHeight: 58).padding(.bottom, 12)
            }
        }
    }
}

/// 赌场礼赠：连续几次押大，送一个礼盒。自己拆，或者送给对方（可能是炸弹）
struct GiftView: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                Glow(color: Theme.gold.opacity(0.25), size: 300)
                ArtImage(name: "gift", size: 170)
                    .phaseAnimator([false, true]) { v, up in v.offset(y: up ? -8 : 8) } animation: { _ in .easeInOut(duration: 1.3) }
            }
            PageTitle(title: "赌场礼赠", subtitle: "礼盒里可能是好东西，也可能是炸弹。自己拆，还是送给对方？").padding(.top, 10)
            Spacer()
            VStack(spacing: 12) {
                if respond.canOpen != false {
                    Button("自己拆开") { Answer.send(GameAction(type: "GIFT", give: false), session) }
                        .buttonStyle(.chunky(.primary, height: 58))
                }
                if respond.canGive != false {
                    Button("送给 \(session.playerName(session.opponent))") { Answer.send(GameAction(type: "GIFT", give: true), session) }
                        .buttonStyle(.chunky(.secondary, height: 54))
                }
            }
            .disabled(session.busy)
            .padding(.bottom, 12)
        }
    }
}

/// 贪婪大亨：二选一。套现（按地产价值拿钱）或吸血（之后对方每存一档钱你白拿 1M）
struct TycoonView: View {
    let session: GameSession
    let respond: Respond

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ArtImage(name: "tycoon", size: 160)
            PageTitle(title: "贪婪大亨", subtitle: "你桌上的地产值 \(money(respond.propValue ?? 0))，选一种发财方式").padding(.top, 10)
            VStack(spacing: 12) {
                choice(icon: "dollarsign.circle.fill", title: "套现 \(money(respond.cash ?? 0))",
                       note: "按地产价值的 \(respond.pct ?? 50)% 拿钱进银行") {
                    Answer.send(GameAction(type: "TYCOON", vampire: false), session)
                }
                choice(icon: "drop.fill", title: "吸血", note: "本局之后对方每存 \(respond.step ?? 3)M，你白拿 1M") {
                    Answer.send(GameAction(type: "TYCOON", vampire: true), session)
                }
            }
            .padding(.top, 22)
            .disabled(session.busy)
            Spacer()
        }
    }

    private func choice(icon: String, title: String, note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.goldLight)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.ui(18, .black))
                    Text(note).font(.ui(13, .bold)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .heavy))
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

/// 恶意收购（轮盘赌）：拿筹码押红黑单双或某个数字，转几次；可以随时带着筹码离开
struct TakeoverView: View {
    let session: GameSession
    let respond: Respond
    @State private var pick: String = "red"
    @State private var number: Int?
    @State private var wager = 1

    var body: some View {
        let lo = respond.min ?? 1
        let hi = max(lo, respond.max ?? lo)
        VStack(spacing: 0) {
            PageTitle(title: "恶意收购 · 轮盘赌", subtitle: "整套\(Meta.current.colorName(respond.color))的争夺：筹码多的赢").padding(.top, 20)
            ZStack {
                ArtImage(name: "rouletteFrame", size: 210)
                ArtImage(name: "rouletteWheel", size: 150)
                    .phaseAnimator([0.0, 360.0]) { v, a in v.rotationEffect(.degrees(a)) } animation: { _ in .linear(duration: 18) }
            }
            .frame(height: 220)
            HStack(spacing: 18) {
                stat("筹码", "\(respond.chips ?? 0)")
                stat("已转", "\(respond.spins ?? 0)/\(respond.maxSpins ?? 3)")
                stat("押中数字", "×\(respond.mult ?? 5)")
            }
            .padding(.top, 8)
            HStack(spacing: 8) {
                ForEach(respond.picks ?? ["red", "black", "odd", "even"], id: \.self) { p in
                    SegmentButton(title: label(p), on: number == nil && pick == p, dark: true) { pick = p; number = nil }
                }
            }
            .padding(.top, 16)
            if let nums = respond.numbers, !nums.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(nums, id: \.self) { n in
                            Button("\(n)") { Haptics.select(); number = n }
                                .font(.num(15))
                                .frame(width: 38, height: 38)
                                .foregroundStyle(number == n ? Theme.navy : .white)
                                .background(Circle().fill(number == n ? Theme.goldLight : Color.white.opacity(0.12)))
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .padding(.top, 8)
            }
            HStack {
                Text("押").font(.ui(15, .black))
                Text("\(wager)").font(.num(26)).frame(minWidth: 40)
                Text("个筹码").font(.ui(15, .black))
                Spacer()
                Stepper("", value: $wager, in: lo...hi).labelsHidden()
            }
            .padding(.top, 12)
            Spacer()
            VStack(spacing: 10) {
                Button("转一次") {
                    let p: JSONValue = number.map { JSONValue.number(Double($0)) } ?? JSONValue.string(pick)
                    Answer.send(GameAction(type: "SPIN", pick: p, wager: min(max(wager, lo), hi)), session)
                }
                .buttonStyle(.chunky(.primary, height: 58))
                if respond.canCashOut == true {
                    Button("带着筹码离开") { Answer.send(GameAction(type: "CASH_OUT"), session) }
                        .buttonStyle(.chunky(.secondary, height: 52))
                }
            }
            .disabled(session.busy)
            .padding(.bottom, 12)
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

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.num(22)).foregroundStyle(Theme.goldLight)
            Text(title).font(.ui(12, .bold)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity)
    }
}
