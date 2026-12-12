import SwiftUI

// MARK: - 地产区里的一项

/// 地产区这一排的一项（网页端 .arow 里的 .bank / .set）：银行那一叠排第一，后面是各套地产，最后是散落的建筑
enum ZoneItem: Identifiable {
    case bank(ids: [Int], total: Int)
    case set(PropSet)
    case loose([Int])

    var id: String {
        switch self {
        case .bank: return "bank"
        case .set(let s): return "set\(s.id)"
        case .loose: return "loose"
        }
    }

    static func items(_ p: PlayerView?) -> [ZoneItem] {
        guard let p else { return [] }
        var out: [ZoneItem] = []
        if !p.bank.isEmpty { out.append(.bank(ids: Array(p.bank.suffix(5)), total: p.bankTotal)) }
        out += p.sets.map { .set($0) }
        if let l = p.loose, !l.isEmpty { out.append(.loose(l)) }
        return out
    }
}

/// 一项的样子：一叠牌（收起时每张只错开 4 点）+ 一行说明
struct ZoneStack: View {
    let item: ZoneItem
    let cardWidth: CGFloat
    /// 错开的方向：自己这块往上（朝外弧），对方那块往下
    let up: Bool

    static let step: CGFloat = 4

    var height: CGFloat { cardWidth / Theme.cardRatio + CGFloat(max(count - 1, 0)) * (isBank ? 0 : Self.step) }
    var width: CGFloat { cardWidth + (isBank ? CGFloat(max(count - 1, 0)) * Self.step : 0) }

    private var isBank: Bool { if case .bank = item { return true }; return false }

    private var ids: [Int] {
        switch item {
        case .bank(let ids, _): return ids
        case .set(let s):
            // 建筑垫在最上面那张地产下面：叠起来最上面还是地产（看得出颜色），建筑从下面露一条边
            let last = s.cards.last.map { [$0] } ?? []
            return Array(s.cards.dropLast()) + [s.house, s.hotel].compactMap { $0 } + last
        case .loose(let l): return l
        }
    }

    private var count: Int { min(ids.count, 6) }

    var body: some View {
        let list = Array(ids.suffix(6))
        let n = list.count
        ZStack(alignment: up ? .bottomLeading : .topLeading) {
            ForEach(Array(list.enumerated()), id: \.element) { i, id in
                CardView(cardId: id, width: cardWidth, asColor: color, shadow: i == n - 1)
                    .offset(x: isBank ? CGFloat(i) * Self.step : 0,
                            y: isBank ? 0 : CGFloat(n - 1 - i) * Self.step * (up ? -1 : 1))
            }
        }
        .frame(width: width, height: height, alignment: up ? .bottomLeading : .topLeading)
        .shadow(color: boosted ? Theme.gold.opacity(0.55) : .clear, radius: 11, y: 6)
        .overlay {
            if case .set(let s) = item, s.mortgage != nil {
                Text("抵押").font(.ui(11, .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.wine))
                    .rotationEffect(.degrees(-12))
            }
        }
    }

    private var color: String? { if case .set(let s) = item { return s.color }; return nil }
    private var boosted: Bool { false }
}

/// 一项下面（对方）/ 上面（自己）的说明：「1/3」「差1→8M」「2M」「银行 8M」
struct ZoneCaption: View {
    let item: ZoneItem
    let mine: Bool

    var body: some View {
        switch item {
        case .bank(_, let total):
            pill(Text("银行 ").font(.ui(12)) + Text("\(total)M").font(.num(13, .semibold)), fg: Theme.ink2, bg: AnyShapeStyle(Theme.mist))
        case .loose:
            pill(Text("待用").font(.ui(12)), fg: Theme.ink2, bg: AnyShapeStyle(Theme.mist))
        case .set(let s):
            if s.mortgage != nil {
                pill(Text("抵押中").font(.ui(12)), fg: Theme.ink2, bg: AnyShapeStyle(Theme.mist))
            } else if s.full {
                pill(Text("\(s.rent)M").font(.num(13, .bold)), fg: Theme.textOn(s.color), bg: AnyShapeStyle(Theme.propertyColor(s.color)))
            } else if s.cards.count == s.size - 1 {
                let full = Meta.current.color(s.color)?.rent.last ?? 0
                pill(Text("差1→\(full)M").font(.num(12, .bold)), fg: mine ? Theme.ink : .white,
                     bg: mine ? AnyShapeStyle(Theme.goldFace) : AnyShapeStyle(Theme.wineGrad))
            } else {
                pill(Text("\(s.cards.count)/\(s.size)").font(.num(13, .semibold)), fg: Theme.ink2, bg: AnyShapeStyle(Theme.mist))
            }
        }
    }

    private func pill(_ t: Text, fg: Color, bg: AnyShapeStyle) -> some View {
        t.foregroundStyle(fg)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(bg))
            .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - 弧

/// 一段圆弧（横穿整块，两头伸到块外面）。up：圆心在下面、弧往上拱；否则圆心在上面、弧往下弯
struct ArcLine: Shape {
    let cx: CGFloat
    let cy: CGFloat
    let r: CGFloat
    let up: Bool

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let ext: CGFloat = 40
        let x0 = max(rect.minX - ext, cx - r * 0.98), x1 = min(rect.maxX + ext, cx + r * 0.98)
        let steps = 48
        for k in 0...steps {
            let x = x0 + (x1 - x0) * CGFloat(k) / CGFloat(steps)
            let d = sqrt(max(0, r * r - (x - cx) * (x - cx)))
            let y = up ? cy - d : cy + d
            if k == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

/// 外弧的弧度（网页端 arcGeom）：两头比正中低 s；矮的块放平一点，最多弯到块宽的 12%
enum ArcMath {
    static func sagitta(_ W: CGFloat, _ H: CGFloat) -> CGFloat {
        max(6, min(W * 0.12, H * max(0.12, min(0.25, 0.14 + (H - 130) / 800))))
    }

    static func radius(_ W: CGFloat, _ s: CGFloat) -> CGFloat { (W * W / 4 + s * s) / (2 * s) }

    /// 沿半径 R 的弧排 n 项：相邻两项（在这条弧上）隔 tw + gap；排不下先让两头各伸出屏幕两成牌宽，再不够就收紧
    static func pitch(n: Int, R: CGFloat, W: CGFloat, tw: CGFloat) -> CGFloat {
        guard n > 1 else { return 0 }
        let want = (tw + 14) / R
        let half = asin(min(0.95, max(0.05, (W / 2 + 0.2 * tw - tw / 2) / R)))
        return min(want, 2 * half / CGFloat(n - 1))
    }
}

// MARK: - 自己的地产区

/// 自己这块：一段圆环（圆心在下方很远处），外弧在上、往上拱；各项沿弧排开，越往两边越低、跟着切线斜过去，说明在外弧那一侧
struct MyZone: View {
    let session: GameSession
    let table: TableState
    let cardWidth: CGFloat

    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            let items = ZoneItem.items(session.view?.players[safe: session.me])
            let s = ArcMath.sagitta(W, H)
            let R1 = ArcMath.radius(W, s)
            let cy = 6 + R1
            let capR = R1 - 9 - 10                       // 说明那一行的中线
            let topR = R1 - 9 - 20 - 6                   // 各叠牌的上沿（离圆心）
            let stackH = cardWidth / Theme.cardRatio + 4 * ZoneStack.step
            let innerR = topR - stackH - 10
            let pitch = ArcMath.pitch(n: items.count, R: topR, W: W, tw: cardWidth)
            ZStack {
                ArcLine(cx: W / 2, cy: cy, r: R1, up: true)
                    .stroke(Theme.goldLine, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                ArcLine(cx: W / 2, cy: cy, r: innerR, up: true)
                    .stroke(Theme.goldLine.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                ForEach(Array(items.enumerated()), id: \.element.id) { k, item in
                    let a = (CGFloat(k) - CGFloat(items.count - 1) / 2) * pitch
                    let stack = ZoneStack(item: item, cardWidth: cardWidth, up: true)
                    let rc = topR - stack.height / 2
                    stack
                        .rotationEffect(.radians(Double(a)))
                        .position(x: W / 2 + rc * sin(a), y: cy - rc * cos(a))
                        .onTapGesture { tap(item) }
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    ZoneCaption(item: item, mine: true)
                        .rotationEffect(.radians(Double(a)))
                        .position(x: W / 2 + capR * sin(a), y: cy - capR * cos(a))
                        .allowsHitTesting(false)
                }
                if items.isEmpty {
                    Text("地产牌打出来会放在这里").font(.ui(13)).foregroundStyle(Theme.ink3)
                        .position(x: W / 2, y: cy - (topR - stackH / 2))
                }
            }
            .frame(width: W, height: H)
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: items.map(\.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("我的地产")
    }

    private func tap(_ item: ZoneItem) {
        switch item {
        case .bank: table.open(.bank(session.me))
        case .set(let s):
            if session.myTurn, let mv = session.options?.moves?.cards.first(where: { s.cards.contains($0.cardId) }) {
                table.open(.move(mv.cardId))
            }
        case .loose: break
        }
    }
}

// MARK: - 对方的地产区

/// 对方那块：和自己这块互为镜像——外弧在下、往下弯（中间最低），挨着中央指示器；上沿是顶栏正中往下凹的一个兜，
/// 对方的手牌张数在兜底；说明在外弧那一侧（牌的下面）
struct OppZone: View {
    let session: GameSession
    let table: TableState
    let cardWidth: CGFloat
    /// 顶栏下面那个兜的最低点（离这块上沿）
    let pocket: CGFloat

    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            let p = session.view?.players[safe: session.opponent]
            let items = ZoneItem.items(p)
            let s = ArcMath.sagitta(W, H)
            let R1 = ArcMath.radius(W, s)
            let cy = H - 6 - R1                           // 圆心在上面
            let capR = R1 - 9 - 10
            let botR = R1 - 9 - 20 - 6                    // 各叠牌的下沿（离圆心）
            let pitch = ArcMath.pitch(n: items.count, R: botR, W: W, tw: cardWidth)
            ZStack {
                Pocket(bottom: pocket)
                    .stroke(Theme.ink.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                ArcLine(cx: W / 2, cy: cy, r: R1, up: false)
                    .stroke(Theme.ink.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                if let p {
                    HandCountChip(count: p.handCount)
                        .position(x: W / 2, y: pocket - 14)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { k, item in
                    let a = (CGFloat(k) - CGFloat(items.count - 1) / 2) * pitch
                    let stack = ZoneStack(item: item, cardWidth: cardWidth, up: false)
                    let rc = botR - stack.height / 2
                    stack
                        .rotationEffect(.radians(Double(-a)))
                        .position(x: W / 2 + rc * sin(a), y: cy + rc * cos(a))
                        .onTapGesture { if case .bank = item { table.open(.bank(session.opponent)) } }
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    ZoneCaption(item: item, mine: false)
                        .rotationEffect(.radians(Double(-a)))
                        .position(x: W / 2 + capR * sin(a), y: cy + capR * cos(a))
                        .allowsHitTesting(false)
                }
                if items.isEmpty, p != nil {
                    Text("\(session.playerName(session.opponent)) 还没有地产").font(.ui(13)).foregroundStyle(Theme.ink3)
                        .position(x: W / 2, y: (pocket + cy + botR) / 2)
                }
                SpeechBubble(session: session, seat: session.opponent)
                    .position(x: W / 2, y: pocket + 26)
            }
            .frame(width: W, height: H)
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: items.map(\.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(session.playerName(session.opponent)) 的地产")
    }
}

/// 顶栏下面那个兜：两头接到屏幕上沿，正中往下凹到 bottom
struct Pocket: Shape {
    let bottom: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX - 10, y: r.minY - 4))
        p.addQuadCurve(to: CGPoint(x: r.maxX + 10, y: r.minY - 4), control: CGPoint(x: r.midX, y: r.minY + bottom * 2 - 4))
        return p
    }
}

// MARK: - 中间一排

/// 中间一排（网页端 .midrow）：对方的颜色格在左、自己的在右，中间是回合指示器
struct MidRow: View {
    let session: GameSession
    let table: TableState
    let height: CGFloat

    var body: some View {
        let v = session.view
        HStack(spacing: 6) {
            side(session.opponent, label: "对手", mine: false)
                .frame(maxWidth: .infinity, alignment: .leading)
            StageGauge(session: session, diameter: min(80, height + 4))
            side(session.me, label: "我方", mine: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: height)
        .overlay(alignment: .top) { grip.offset(y: -6) }
        .overlay(alignment: .bottom) { grip.offset(y: 6) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(v.map { _ in StageText.line(session) } ?? "")
    }

    private var grip: some View {
        Capsule().fill(Theme.ink.opacity(0.3)).frame(width: 40, height: 5).accessibilityHidden(true)
    }

    @ViewBuilder
    private func side(_ seat: Int, label: String, mine: Bool) -> some View {
        let p = session.view?.players[safe: seat]
        let need = session.view?.setsToWin ?? 3
        let full = p?.fullColors ?? []
        let off = session.info?.player(seat)?.online == false
        let matchPoint = session.view?.isOver == false && need > 1 && full.count == need - 1
        let text = off ? "离线" : matchPoint ? "赛点" : label
        let tag = Text(text)
            .font(.ui(11, matchPoint && !off ? .bold : .regular))
            .foregroundStyle(matchPoint && !off ? .white : Theme.ink2)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Capsule().fill(matchPoint && !off ? AnyShapeStyle(Theme.wineGrad) : AnyShapeStyle(Theme.paper)))
            .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.12), lineWidth: 1))
        HStack(spacing: 6) {
            if mine {
                SetSlots(full: full, need: need)
                tag
            } else {
                tag
                SetSlots(full: full, need: need)
            }
        }
    }
}

/// 回合台（网页端 .gauge）：270° 的圆弧，缺口朝下。出牌不限时，中间是 ↑ / ↓ 指向该出牌的一方；回应 / 弃牌有倒计时，
/// 弧条顺时针走掉，中间是剩下的秒数。缺口那一圈的金点是这回合还能出几张
struct StageGauge: View {
    let session: GameSession
    let diameter: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let v = session.view
            let over = v?.isOver == true
            let clockSeat = session.clock?.seat ?? v?.activePlayer
            let mineNow = clockSeat == session.me
            let total = (session.clock?.total ?? 0) / 1000
            let left = session.clockDeadline.map { max(0, $0.timeIntervalSince(ctx.date)) } ?? 0
            let hasClock = !over && session.clock != nil && total > 0
            let frac = hasClock ? CGFloat(left / total) : 1
            let D = diameter
            let lw = D * 0.07
            let won = over && v?.result?.winner == session.me
            ZStack {
                GaugeArc().stroke(Theme.ink.opacity(0.07), style: StrokeStyle(lineWidth: lw, lineCap: .round))
                GaugeArc().trim(from: 0, to: frac)
                    .stroke(over ? (won ? Theme.gold : Theme.ink.opacity(0.16)) : mineNow ? Theme.wineHi : Theme.wineHi.opacity(0.3),
                            style: StrokeStyle(lineWidth: lw, lineCap: .round))
                if over {
                    Text(v?.result?.winner == nil ? "平" : won ? "胜" : "负").font(.num(D * 0.3, .heavy)).foregroundStyle(Theme.ink)
                } else if hasClock {
                    HStack(alignment: .lastTextBaseline, spacing: 1) {
                        Text("\(Int(left.rounded(.up)))").font(.num(D * 0.34, .heavy))
                        Text("s").font(.ui(D * 0.14, .bold)).foregroundStyle(Theme.ink2)
                    }
                    .foregroundStyle(Theme.ink)
                } else {
                    Image(systemName: mineNow ? "arrow.down" : "arrow.up")
                        .font(.system(size: D * 0.3, weight: .semibold))
                        .foregroundStyle(mineNow ? Theme.wine : Theme.ink2)
                        .contentTransition(.symbolEffect(.replace))
                }
                if let v, v.phase == "play" { dots(v, D: D, mine: mineNow) }
            }
            .frame(width: D, height: D)
        }
        .accessibilityElement()
        .accessibilityLabel(StageText.line(session))
    }

    private func dots(_ v: GameView, D: CGFloat, mine: Bool) -> some View {
        let n = max(v.turn.max, 1)
        let sp: Double = n <= 3 ? 24 : n == 4 ? 20 : 17
        let mid = Double(n - 1) / 2
        return ZStack {
            ForEach(0..<n, id: \.self) { k in
                let on = k < v.turn.playsLeft
                let a = (90 - (Double(k) - mid) * sp) * .pi / 180
                Circle()
                    .fill(on ? (mine ? Theme.gold : Theme.goldHi) : Theme.ink.opacity(0.12))
                    .frame(width: D * 0.09, height: D * 0.09)
                    .position(x: D * (0.5 + 0.45 * cos(a)), y: D * (0.5 + 0.45 * sin(a)))
            }
        }
        .frame(width: D, height: D)
    }
}

/// 回合台的弧：从右下角出发，逆时针经过正上方，到左下角（270°），trim 剩下的那段停在右下角
struct GaugeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) * 0.4
        let steps = 60
        for k in 0...steps {
            let t = (45.0 - 270.0 * Double(k) / Double(steps)) * .pi / 180
            let pt = CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t))
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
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
                    .font(b.text.count <= 2 ? .system(size: 26) : .ui(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.paper))
                    .shadow(color: Theme.ink.opacity(0.14), radius: 10, y: 4)
                    .fixedSize()
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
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
    }
}
