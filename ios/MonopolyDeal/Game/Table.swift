import SwiftUI
import UIKit
import DealCore

// 对局桌面（网页端 gameHTML + layoutArcs）：位置全部由 DealCore 的 TableLayout 算（照网页端的排版一行行搬过来），
// 这里只按网页端最后生效的样式（线框风格）画。坐标是整个屏幕（含安全区），左上角为原点。
// 叠放顺序照网页端的层叠：对方那块（整块转了 180°，自成一层）→ 自己那块的圆环、拉把、牌 → 出牌区 → 中间一排 → 主按钮 → 顶栏 → 自己的手牌张数

// MARK: - 量字宽（网页端 offsetWidth）

enum TextWidth {
    static func of(_ s: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        let f = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        return (s as NSString).size(withAttributes: [.font: f]).width
    }
}

// MARK: - 地产区里的一项

/// 一组下面的说明（网页端 .cap）：「1/3」「差1→8M」「2M」「银行 8M」「抵押中」「散落建筑」。挤的时候（.tight）藏起 na 那部分
struct Caption: Equatable {
    enum Style: Equatable { case plain, bank, full(String), near, mortgaged }
    var style: Style
    var main: String
    var na: String? = nil
    var naFirst = false
    var boost: Int? = nil

    var pad: CGFloat {
        switch style {
        case .plain, .bank: return 7
        default: return 4
        }
    }

    var mainWeight: UIFont.Weight {
        switch style {
        case .bank, .full: return .semibold
        default: return .bold
        }
    }

    func width(tight: Bool) -> Double {
        var w = TextWidth.of(main, size: 11, weight: mainWeight)
        if !tight, let na { w += TextWidth.of(na, size: 11, weight: .bold) }
        if let boost { w += TextWidth.of("×\(boost)", size: 11, weight: .heavy) + 2 }
        w += pad * 2
        return Double((tight ? w : max(60, w)).rounded())
    }
}

struct TableEntry: Identifiable {
    enum Kind { case bank, set, loose }
    let kind: Kind
    let id: String
    /// 叠里的牌（DOM 顺序：越往后越在上面）
    let ids: [Int]
    let set: PropSet?
    let cap: Caption
}

enum TableEntries {
    /// 网页端 tableHTML：银行（最近 5 张）排第一，然后各组地产，最后散落的建筑
    static func of(_ p: PlayerView?) -> [TableEntry] {
        guard let p else { return [] }
        var out: [TableEntry] = []
        if !p.bank.isEmpty {
            out.append(TableEntry(kind: .bank, id: "bank", ids: Array(p.bank.suffix(5)), set: nil,
                                  cap: Caption(style: .bank, main: "\(p.bankTotal)M", na: "银行 ", naFirst: true)))
        }
        for s in p.sets {
            // 建筑垫在最上面那张地产下面：叠起来最上面还是地产（看得出颜色），建筑从下面露一条边
            let ids = Array(s.cards.dropLast()) + [s.house, s.hotel].compactMap { $0 } + Array(s.cards.suffix(1))
            let near = !s.full && s.cards.count == s.size - 1
            let boosted = s.full && (p.boost?.colors.contains(s.color) ?? false)
            let cap: Caption
            if s.mortgage != nil {
                cap = Caption(style: .mortgaged, main: "抵押中")
            } else if s.full {
                cap = Caption(style: .full(s.color), main: "\(s.rent)M", boost: boosted ? p.boost?.mult : nil)
            } else if near {
                let rent = Meta.current.color(s.color)?.rent ?? []
                let top = rent.indices.contains(s.size - 1) ? rent[s.size - 1] : (rent.last ?? 0)
                cap = Caption(style: .near, main: "差1", na: "→\(top)M")
            } else {
                cap = Caption(style: .plain, main: "\(s.cards.count)/\(s.size)")
            }
            out.append(TableEntry(kind: .set, id: "set\(s.id)", ids: ids, set: s, cap: cap))
        }
        if let l = p.loose, !l.isEmpty {
            out.append(TableEntry(kind: .loose, id: "loose", ids: l, set: nil, cap: Caption(style: .plain, main: "散落建筑")))
        }
        return out
    }

    static func input(_ e: [TableEntry]) -> [ItemInput] {
        e.map { ItemInput(kind: $0.kind == .bank ? .bank : .set, n: $0.ids.count, capW: $0.cap.width(tight: false), capWT: $0.cap.width(tight: true)) }
    }

    /// 手牌张数小牌子（.zcount .hc）：左 4 + 小牌背 11 + 3 + 「×n」+ 右 7，高 20（外框 24）
    static func countWidth(_ n: Int) -> Double {
        Double((4 + 11 + 3 + TextWidth.of("×\(n)", size: 11, weight: .bold) + 7).rounded())
    }
}

// MARK: - 桌面

struct WebTable: View {
    let session: GameSession
    let table: TableState
    let size: CGSize
    let safe: EdgeInsets
    let split: Bool

    var body: some View {
        let v = session.view
        let meP = v?.players[safe: session.me]
        let opP = v?.players[safe: session.opponent]
        let meE = TableEntries.of(meP)
        let opE = TableEntries.of(opP)
        let hand = HandOrder.sorted(meP?.hand ?? [])
        let myCount = hand.count
        let opCount = opP?.handCount ?? 0
        let stake = v?.stake ?? 1
        var inp = TableInput(W: size.width, H: size.height,
                             safe: TInsets(t: safe.top, r: safe.trailing, b: safe.bottom, l: safe.leading),
                             ratio: Double(Theme.cardRatio),
                             me: SideInput(items: TableEntries.input(meE), zcW: TableEntries.countWidth(myCount), zcH: 24),
                             opp: SideInput(items: TableEntries.input(opE), zcW: TableEntries.countWidth(opCount), zcH: 24),
                             handN: hand.count, stake: stake)
        inp.split = split
        inp.stakeW = StakeBadge.width(stake)
        inp.scrollMe = table.scroll["me"]
        inp.scrollOpp = table.scroll["opp"]
        inp.freshMe = table.fresh["me"]
        inp.freshOpp = table.fresh["opp"]
        if let zo = table.zoneOpen { inp.openKey = zo.key; inp.openX = zo.x }
        if let t = table.target {
            let list = t.owner == session.me ? meE : opE
            let f = list.firstIndex { TargetLook.of($0, t, seat: t.owner).pick || !TargetLook.of($0, t, seat: t.owner).cards.isEmpty }
            if t.owner == session.me { inp.focusMe = f } else { inp.focusOpp = f }
        }
        let L = TableLayout.compute(inp)
        // 拉开的地产区最多能拉多高（网页端 zoneMax）：最高那叠每张错开到牌高的 22%，不超过中间一排能让出的高度
        let room = L.V.mid.h + 6
        func zoneMax(_ z: ZoneLayout) -> Double {
            z.maxN > 1 ? max(0, min(room, (z.th * 0.22 - TableKit.zc) * Double(z.maxN - 1) + 8)) : 0
        }
        var zf = 0.0
        if let zo = table.zoneOpen {
            let M = zoneMax(zo.key == "me" ? L.me : L.opp)
            zf = min(1, max(0, zo.x) / max(12, M * 0.6))
        }
        return ZStack(alignment: .topLeading) {
            // 对方那块：整块转 180°（自成一层：张数、拉把都在这块里面）
            ZoneLayer(session: session, table: table, z: L.opp, entries: opE, mine: false, count: opCount, maxPull: zoneMax(L.opp))
                .frame(width: L.V.opp.w, height: L.V.opp.h, alignment: .topLeading)
                .rotationEffect(.degrees(180))
                .offset(x: L.V.opp.x, y: L.V.opp.y)
                .zIndex(table.zoneOpen?.key == "opp" ? 3 : 0)
            // 自己那块（张数在最上面一层，单独放）
            ZoneLayer(session: session, table: table, z: L.me, entries: meE, mine: true, count: myCount, withCount: false, maxPull: zoneMax(L.me))
                .frame(width: L.V.me.w, height: L.V.me.h, alignment: .topLeading)
                .offset(x: L.V.me.x, y: L.V.me.y)
                .zIndex(table.zoneOpen?.key == "me" ? 3 : 0)
            HandLayer(session: session, table: table, L: L, hand: hand,
                      meBoxes: ItemBox.boxes(L.me, entries: meE, seat: session.me, key: "me"),
                      oppBoxes: ItemBox.boxes(L.opp, entries: opE, seat: session.opponent, key: "opp"))
                .frame(width: L.V.hand.w, height: L.V.hand.h, alignment: .topLeading)
                .offset(x: L.V.hand.x, y: L.V.hand.y)
                .zIndex(1)
            // 拉开地产区时中间一排模糊淡出（网页端 --zf）
            MidLayer(session: session, table: table, L: L)
                .frame(width: L.V.mid.w, height: L.V.mid.h, alignment: .topLeading)
                .opacity(1 - zf)
                .blur(radius: 8 * zf)
                .allowsHitTesting(zf < 0.01)
                .offset(x: L.V.mid.x, y: L.V.mid.y)
                .zIndex(2)
            if stake > 1, zf < 0.01 {
                StakeBadge(stake: stake)
                    .position(x: L.V.mid.x + L.mid.stageLeft + L.mid.D / 2, y: L.V.mid.y + L.mid.stageTop - 6 - 11)
                    .allowsHitTesting(false)
                    .zIndex(2)
            }
            DockLayer(session: session, table: table, L: L)
                .frame(width: L.V.dock.w, height: L.V.dock.h, alignment: .topLeading)
                .offset(x: L.V.dock.x, y: L.V.dock.y)
                .zIndex(5)
            TopBar(session: session, table: table)
                .frame(width: L.V.bar.w, height: L.V.bar.h)
                .offset(x: L.V.bar.x, y: L.V.bar.y)
                .zIndex(6)
            if let zc = L.me.zcount {
                CountChip(count: myCount, over: myCount > (v?.rules?.handLimit ?? 7))
                    .frame(width: zc.w, height: zc.h, alignment: .topLeading)
                    .rotationEffect(.radians(zc.rot))
                    .offset(x: L.V.me.x + zc.left, y: L.V.me.y + zc.top)
                    .allowsHitTesting(false)
                    .zIndex(30)
            }
            // 倍率弧（网页端 .dock.picking 的 .pk，z-index 32）：盖在最上面，底边和主按钮底边齐
            if PlayFlow.pickOn(session, table), let id = table.pick {
                let w = L.V.dock.w - 20
                let h = PickArc.height(session, id: id, W: w)
                PickArc(session: session, table: table, id: id, W: w)
                    .frame(width: w, height: h, alignment: .topLeading)
                    .offset(x: L.V.dock.x + 10, y: L.V.dock.y + L.V.btn - h)
                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .bottom)))
                    .zIndex(32)
            }
            // 拖着的手牌（网页端 .ghost.drag，z-index 46）
            if let d = table.drag {
                DragGhost(d: d).zIndex(46)
            }
            // 说话气泡：挂在各自的手牌张数旁边（网页端 nameEl）
            if let zc = L.opp.zcount {
                SpeechBubble(session: session, seat: session.opponent)
                    .position(x: L.V.opp.maxX - zc.left - zc.w / 2, y: L.V.opp.maxY - zc.top - zc.h / 2 + 34)
                    .zIndex(40)
            }
            if let zc = L.me.zcount {
                SpeechBubble(session: session, seat: session.me)
                    .position(x: min(L.V.me.x + zc.left + zc.w / 2, size.width - 90), y: L.V.me.y + zc.top - 26)
                    .zIndex(40)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

// MARK: - 圆环、多边形

/// 网页端 SVG path（M / L / A / Z）照原样画：A 是端点式圆弧，换成圆心式再画
struct RingShape: Shape {
    let cmds: [PathCmd]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        var cur = CGPoint.zero
        for c in cmds {
            switch c {
            case .move(let x, let y):
                cur = CGPoint(x: x, y: y)
                p.move(to: cur)
            case .line(let x, let y):
                cur = CGPoint(x: x, y: y)
                p.addLine(to: cur)
            case .arc(let r, let large, let sweep, let x, let y):
                let to = CGPoint(x: x, y: y)
                Self.arc(&p, from: cur, to: to, r: r, large: large, sweep: sweep)
                cur = to
            case .close:
                p.closeSubpath()
            }
        }
        return p
    }

    /// SVG 规范附录 F.6.5：端点式（起点、终点、半径、大弧、方向）换成圆心式
    static func arc(_ p: inout Path, from a: CGPoint, to b: CGPoint, r r0: Double, large: Bool, sweep: Bool) {
        let ax = Double(a.x), ay = Double(a.y), bx = Double(b.x), by = Double(b.y)
        let x1p = (ax - bx) / 2, y1p = (ay - by) / 2
        var r = r0
        let lam = (x1p * x1p + y1p * y1p) / (r * r)
        if lam > 1 { r *= lam.squareRoot() }
        let num = max(0, r * r - x1p * x1p - y1p * y1p)
        let den = x1p * x1p + y1p * y1p
        guard den > 1e-12 else { return }
        let coef = (large == sweep ? -1.0 : 1.0) * (num / den).squareRoot()
        let cxp = coef * y1p, cyp = -coef * x1p
        let cx = cxp + (ax + bx) / 2, cy = cyp + (ay + by) / 2
        let t1 = atan2(y1p - cyp, x1p - cxp)
        let t2 = atan2(-y1p - cyp, -x1p - cxp)
        var dt = t2 - t1
        if sweep && dt < 0 { dt += 2 * Double.pi }
        if !sweep && dt > 0 { dt -= 2 * Double.pi }
        // 按参数式取点（y 向下的坐标里和 SVG 一样）：一段 1° 以内，大半径的弧也画得圆
        let steps = max(8, Int(abs(dt) / (Double.pi / 180)))
        for i in 1...steps {
            let t = t1 + dt * Double(i) / Double(steps)
            p.addLine(to: CGPoint(x: cx + r * cos(t), y: cy + r * sin(t)))
        }
    }
}

struct PolygonShape: Shape {
    let points: [TPoint]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard let f = points.first else { return p }
        p.move(to: CGPoint(x: f.x, y: f.y))
        for q in points.dropFirst() { p.addLine(to: CGPoint(x: q.x, y: q.y)) }
        p.closeSubpath()
        return p
    }
}

/// 线框风格的几种虚线：1.5 宽、7 实 5 空
enum TableColors {
    static let dash = StrokeStyle(lineWidth: 1.5, dash: [7, 5])
    static let ringMe = Color(hex: 0xdab968)
    static let ringOpp = Color(hex: 0xd1d0cf)
    static let ringHand = Color(hex: 0xe9d8b2)
}

// MARK: - 地产区

struct ZoneLayer: View {
    let session: GameSession
    let table: TableState
    let z: ZoneLayout
    let entries: [TableEntry]
    let mine: Bool
    let count: Int
    var withCount = true
    /// 最多能拉开多高（0：没有叠起来的，拉把藏起来）
    var maxPull: Double = 0

    /// 横着拖时按下那一刻的角度
    @State private var dragFrom: Double?
    /// 拖拉把时按下那一刻拉开了多少
    @State private var pullFrom: Double?

    private var key: String { mine ? "me" : "opp" }

    var body: some View {
        ZStack(alignment: .topLeading) {
            let dropZone = table.drag?.target?.mark == "zone:\(key)"
            RingShape(cmds: z.arcPath)
                .stroke(dropZone ? Theme.wine : mine ? TableColors.ringMe : TableColors.ringOpp,
                        style: dropZone ? StrokeStyle(lineWidth: 2.5) : TableColors.dash)
                .allowsHitTesting(false)
            if mine { grip }
            items
            if !mine { grip.zIndex(31) }
            if withCount, let zc = z.zcount {
                CountChip(count: count, over: false)
                    .frame(width: zc.w, height: zc.h, alignment: .topLeading)
                    .rotationEffect(.degrees(180))
                    .rotationEffect(.radians(zc.rot))
                    .offset(x: zc.left, y: zc.top)
                    .allowsHitTesting(false)
                    .zIndex(30)
            }
        }
    }

    /// 拉把（网页端 .zgrip）：往外拖（我的往上、对方的往下）这一块跟着长高、每叠摊开，往回推收矮；点一下在收起 / 最高之间切换
    private var grip: some View {
        let open = table.zoneOpen?.key == key && (table.zoneOpen?.x ?? 0) > 0.5
        return Capsule()
            .fill(Theme.ink.opacity(open || pullFrom != nil ? 0.45 : 0.3))
            .frame(width: z.grip.w, height: z.grip.h)
            .frame(width: z.grip.w + 32, height: z.grip.h + 28)
            .contentShape(Rectangle())
            .offset(x: z.grip.x - 16, y: z.grip.y - 14)
            .opacity(z.gripIdle || maxPull <= 0 ? 0 : 1)
            .allowsHitTesting(!z.gripIdle && maxPull > 0)
            .gesture(pull)
            .onTapGesture { togglePull() }
            .accessibilityLabel("\(open ? "收起" : "展开")\(mine ? "我的" : "对方的")地产区")
            .accessibilityAddTraits(.isButton)
    }

    private var pull: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { g in
                let dir: Double = mine ? -1 : 1
                if pullFrom == nil {
                    pullFrom = table.zoneOpen?.key == key ? table.zoneOpen!.x : 0
                    Haptics.tap()
                    SoundFX.shared.play("tap")
                }
                var x = pullFrom! + Double(g.translation.height) * dir
                if x > maxPull { x = maxPull + Self.rubber(x - maxPull) }
                table.zoneOpen = ZoneOpen(key: key, x: max(0, x))
            }
            .onEnded { g in
                let dir: Double = mine ? -1 : 1
                let now = table.zoneOpen?.key == key ? table.zoneOpen!.x : 0
                let v = Double(g.predictedEndTranslation.height - g.translation.height) * dir
                var target = max(0, min(maxPull, now + v * 0.5))
                if target < 10 { target = 0 }
                pullFrom = nil
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                    table.zoneOpen = target > 0 ? ZoneOpen(key: key, x: target) : nil
                }
            }
    }

    private func togglePull() {
        Haptics.tap()
        SoundFX.shared.play("tap")
        let open = table.zoneOpen?.key == key && (table.zoneOpen?.x ?? 0) > 0.5
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            table.zoneOpen = open ? nil : ZoneOpen(key: key, x: maxPull)
        }
    }

    private var items: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(z.items.enumerated()), id: \.element.index) { k, it in
                if entries.indices.contains(it.index) {
                    let e = entries[it.index]
                    let look = table.target.map { TargetLook.of(e, $0, seat: mine ? session.me : session.opponent) } ?? TargetLook()
                    ZoneItemView(entry: e, item: it, tw: z.tw, inv: z.inv, mine: mine, look: look, zstep: z.zstep,
                                 dropOn: table.drag?.target?.mark == "item:\(key):\(e.id)")
                        .frame(width: it.w, height: it.h, alignment: .topLeading)
                        .rotationEffect(.radians(it.ar), anchor: .top)
                        .offset(x: it.x, y: it.y)
                        .zIndex(Double(k + 1))
                        .onTapGesture { tap(e) }
                        .onLongPressGesture(minimumDuration: 0.45, maximumDistance: 6) {
                            // 长按一组：放大看最上面那张
                            guard let top = e.ids.last else { return }
                            Haptics.thump()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { table.peek = PeekInfo(cardId: top, asColor: e.set?.color) }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(label(e))
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
        .frame(width: z.W, height: z.H, alignment: .topLeading)
        .clipShape(ClipIf(points: z.clip))
        .contentShape(Rectangle())
        .simultaneousGesture(slide, including: z.range == nil ? .subviews : .all)
        .zIndex(1)
    }

    /// 放不下时整排沿圆环左右滑（网页端 arcSlide）：跟着手指转，滑过头像橡皮筋，松手按甩的速度吸到附近正对中线的一组。
    /// 对方那块整块转了 180°：屏幕上往右拖，块里是往左
    private var slide: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { g in
                guard let rg = z.range, abs(g.translation.width) > abs(g.translation.height) || dragFrom != nil else { return }
                if dragFrom == nil { dragFrom = z.a0 }
                let sign: Double = mine ? 1 : -1
                var v = dragFrom! + sign * Double(g.translation.width) / z.Ra
                if v > rg.hi { v = rg.hi + Self.rubber((v - rg.hi) * z.Ra) / z.Ra } else if v < rg.lo { v = rg.lo - Self.rubber((rg.lo - v) * z.Ra) / z.Ra }
                table.scroll[key] = v
                table.fresh[key] = nil
            }
            .onEnded { g in
                guard let rg = z.range, let s0 = dragFrom else { dragFrom = nil; return }
                dragFrom = nil
                let sign: Double = mine ? 1 : -1
                let want = s0 + sign * Double(g.predictedEndTranslation.width) / z.Ra
                var best = want, bd = Double.infinity
                for r in z.rel {
                    let v = max(rg.lo, min(rg.hi, -r))
                    if abs(v - want) < bd { bd = abs(v - want); best = v }
                }
                Haptics.select()
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { table.scroll[key] = best }
            }
    }

    /// iOS 橡皮筋：越拉越紧，最多 120
    static func rubber(_ d: Double) -> Double { (1 - 1 / ((d * 0.55) / 120 + 1)) * 120 }

    private func tap(_ e: TableEntry) {
        let seat = mine ? session.me : session.opponent
        if table.target != nil {
            if e.kind != .bank { PlayFlow.tapSet(e.set, loose: e.kind == .loose, seat: seat, session: session, table: table) }
            return
        }
        switch e.kind {
        case .bank:
            table.open(.bank(seat))
        case .set:
            if mine, session.myTurn, let s = e.set, let mv = session.options?.moves?.cards.first(where: { s.cards.contains($0.cardId) }) {
                table.open(.move(mv.cardId))
            }
        case .loose:
            break
        }
    }

    private func label(_ e: TableEntry) -> String {
        let who = mine ? "我的" : "对方的"
        switch e.kind {
        case .bank: return "\(who)银行，\(e.cap.main)"
        case .loose: return "散落的建筑"
        case .set:
            guard let s = e.set else { return "" }
            let k = Meta.current.colorName(s.color)
            var t = "\(who)\(k)，\(s.cards.count)/\(s.size)"
            if s.full { t += "，已成套，租金 \(s.rent)M" } else if s.cards.count == s.size - 1 { t += "，差 1 张成套" }
            if s.mortgage != nil { t += "，抵押中" }
            return t
        }
    }
}

/// 花瓣滑着看时只露出正中那几组；不滑时不裁
struct ClipIf: Shape {
    let points: [TPoint]?
    func path(in rect: CGRect) -> Path {
        if let points { return PolygonShape(points: points).path(in: rect) }
        return Path(rect.insetBy(dx: -4000, dy: -4000))
    }
}

/// 一项：顶上说明（18 高），下面隔 4 是牌叠（按扇形投影：外弧那头宽、靠圆心那头窄）
struct ZoneItemView: View {
    let entry: TableEntry
    let item: PlacedItem
    let tw: Double
    let inv: Bool
    let mine: Bool
    var look = TargetLook()
    /// 一叠里每张错开多少（拉开地产区时变大）
    var zstep: Double = TableKit.zc
    /// 拖着的牌正对着这一组（网页端 .set.drop / .bank.drop）：整叠浮起来一点、描一圈酒红
    var dropOn = false

    var body: some View {
        let th = tw / Double(Theme.cardRatio)
        let quad = Projective.quad(w: item.stW, h: item.stH, item.quad)
        ZStack(alignment: .topLeading) {
            stack(th: th)
                .frame(width: item.stW, height: item.stH, alignment: .topLeading)
                .background {
                    // 能选的那一组（网页端 .set.pick）：整叠浮起来一点、透出酒红的光
                    if look.pick { PickGlow(corner: tw * 0.075) }
                    if dropOn {
                        RoundedRectangle(cornerRadius: tw * 0.075).fill(Color.white)
                            .padding(-3)
                            .overlay(RoundedRectangle(cornerRadius: tw * 0.075 + 3).stroke(Theme.wine.opacity(0.45), lineWidth: 3).padding(-3))
                    }
                }
                .projectionEffect(ProjectionTransform(quad.transform3D))
                .offset(x: (item.w - item.stW) / 2, y: 22 + (look.pick ? -3 : 0) + (dropOn ? -4 : 0))
            if !(item.tight && entry.cap.style == .mortgaged) {
                CaptionView(cap: entry.cap, tight: item.tight, mine: mine)
                    .rotationEffect(.degrees(inv ? 180 : 0))
                    .frame(width: item.w, height: 18)
            }
        }
        .opacity(look.dim ? 0.3 : 1)
        .animation(.easeOut(duration: 0.24), value: look)
    }

    @ViewBuilder
    private func stack(th: Double) -> some View {
        let n = entry.ids.count
        let w = CGFloat(tw)
        if entry.kind == .bank {
            ZStack(alignment: .topLeading) {
                ForEach(Array(entry.ids.enumerated()), id: \.offset) { i, id in
                    CardView(cardId: id, width: w)
                        .offset(x: CGFloat(i) * 4)
                }
            }
        } else {
            // 叠起来的地产（透视）：越上面的牌离人越近——按 perspective 520 放大一点（以牌叠上沿正中为准），影子更重
            ZStack(alignment: .topLeading) {
                ForEach(Array(entry.ids.enumerated()), id: \.offset) { i, id in
                    let zt = Double(i) * (6 + Double(n) * 1.5)
                    let s = 520 / (520 - zt)
                    let pk = look.cards.contains(id)
                    CardView(cardId: id, width: w, asColor: entry.set?.color, shadow: false)
                        .shadow(color: Theme.ink.opacity(0.1 + 0.03 * Double(i)), radius: (3 + 2.5 * Double(i)) / 2, y: 1 + 1.5 * Double(i))
                        .shadow(color: pk ? Theme.wine.opacity(0.5) : .clear, radius: 11, y: 8)
                        .scaleEffect(CGFloat(s), anchor: UnitPoint(x: CGFloat(item.stW / 2 / tw), y: CGFloat(-Double(i) * zstep / th)))
                        .offset(y: CGFloat(Double(i) * zstep))
                        .zIndex(pk ? 100 : Double(i))
                }
            }
        }
    }
}

extension Projective {
    var transform3D: CATransform3D {
        var t = CATransform3DIdentity
        t.m11 = m11; t.m12 = m12; t.m13 = 0; t.m14 = m13
        t.m21 = m21; t.m22 = m22; t.m23 = 0; t.m24 = m23
        t.m31 = 0; t.m32 = 0; t.m33 = 1; t.m34 = 0
        t.m41 = m31; t.m42 = m32; t.m43 = 0; t.m44 = m33
        return t
    }
}

/// 说明胶囊（线框风格：普通的浅灰底 + 1px 黑描边；成套的淡色底 + 同色描边；差一张的金 / 酒红）
struct CaptionView: View {
    let cap: Caption
    let tight: Bool
    let mine: Bool

    var body: some View {
        let st = style
        HStack(spacing: 0) {
            if let na = cap.na, cap.naFirst, !tight { Text(na).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(st.na) }
            Text(cap.main).font(.system(size: 11, weight: Font.Weight(ui: cap.mainWeight)).monospacedDigit()).foregroundStyle(st.fg)
            if let na = cap.na, !cap.naFirst, !tight { Text(na).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(st.na) }
            if let b = cap.boost { Text(" ×\(b)").font(.system(size: 11, weight: .heavy).monospacedDigit()).foregroundStyle(Theme.goldDeep) }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, cap.pad)
        .frame(minWidth: tight ? 0 : 60)
        .frame(height: 18)
        .background(Capsule().fill(st.bg))
        .overlay(Capsule().strokeBorder(st.ring, lineWidth: st.lw))
    }

    private struct Look { var bg: Color; var fg: Color; var na: Color; var ring: Color; var lw: CGFloat }

    private var style: Look {
        switch cap.style {
        case .plain:
            return Look(bg: Theme.mist2, fg: Theme.ink2, na: Theme.ink2, ring: Theme.ink, lw: 1)
        case .bank:
            return Look(bg: Theme.mist2, fg: Theme.ink, na: Theme.ink2, ring: Theme.ink, lw: 1)
        case .full(let k):
            let c = Theme.propertyColor(k)
            return Look(bg: Theme.mix(k, 0.16), fg: Theme.ink, na: Theme.ink, ring: c, lw: 1.5)
        case .near:
            return mine
                ? Look(bg: Color(hex: 0xf7f1e4), fg: Color(hex: 0x795d1f), na: Color(hex: 0x795d1f), ring: Theme.gold, lw: 1.5)
                : Look(bg: Color(hex: 0xf2e8eb), fg: Theme.wine, na: Theme.wine, ring: Theme.wineHi, lw: 1.5)
        case .mortgaged:
            return Look(bg: Theme.mist, fg: Theme.ink2, na: Theme.ink2, ring: Theme.ink2, lw: 1.5)
        }
    }
}

extension Font.Weight {
    init(ui w: UIFont.Weight) {
        switch w {
        case .semibold: self = .semibold
        case .heavy: self = .heavy
        case .medium: self = .medium
        case .regular: self = .regular
        default: self = .bold
        }
    }
}

/// 手牌张数（网页端 .zcount .hc）：小牌背 + ×n，一圈细描边；超过手牌上限时数字变酒红
struct CountChip: View {
    let count: Int
    let over: Bool

    var body: some View {
        HStack(spacing: 3) {
            CardView(cardId: nil, width: 11, shadow: false, corner: 2)
                .shadow(color: Theme.ink.opacity(0.18), radius: 1.5, x: -1)
            Text("×\(count)")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(over ? Theme.wine : Theme.ink)
        }
        .padding(.leading, 4)
        .padding(.trailing, 7)
        .frame(height: 20)
        .background(Capsule().fill(over ? Color(hex: 0xf2e8eb) : Color.clear))
        .overlay(Capsule().strokeBorder(over ? Theme.wineHi : Theme.ink.opacity(0.22), lineWidth: 1.2))
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("手牌 \(count) 张")
    }
}

/// 本局倍率牌子（网页端 .zstake）：挂在对方外弧外面、回合台正上方
struct StakeBadge: View {
    let stake: Int

    static func width(_ s: Int) -> Double {
        Double((8 + TextWidth.of("本局", size: 10, weight: .bold) + 4 + TextWidth.of("×\(s)", size: 14, weight: .heavy) + 8).rounded())
    }

    var body: some View {
        HStack(spacing: 4) {
            Text("本局").font(.system(size: 10, weight: .bold))
            Text("×\(stake)").font(.system(size: 14, weight: .heavy).monospacedDigit())
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(Theme.goldFace))
        .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.22), lineWidth: 1.2))
        .fixedSize()
    }
}

// MARK: - 中间一排

struct MidLayer: View {
    let session: GameSession
    let table: TableState
    let L: TableLayout

    var body: some View {
        let m = L.mid
        ZStack(alignment: .topLeading) {
            SideGrid(session: session, seat: session.opponent, mine: false)
                .frame(width: m.sideOpp.w, height: m.sideOpp.h, alignment: .topLeading)
                .scaleEffect(m.sideOpp.scale, anchor: .topLeading)
                .offset(x: m.sideOpp.left, y: m.sideOpp.top)
            SideGrid(session: session, seat: session.me, mine: true)
                .frame(width: m.sideMe.w, height: m.sideMe.h, alignment: .topLeading)
                .scaleEffect(m.sideMe.scale, anchor: .topLeading)
                .offset(x: m.sideMe.left, y: m.sideMe.top)
            Button {
                Haptics.tap()
                if session.view?.isOver == true { table.open(.result) } else { table.open(.log) }
            } label: {
                GaugeView(session: session, D: m.D)
            }
            .buttonStyle(PressScale())
            .frame(width: m.D, height: m.D)
            .offset(x: m.stageLeft, y: m.stageTop)
        }
    }
}

/// 按下缩一点（网页端 :active { transform: scale(.97) }）
struct PressScale: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// 中间一排两边（网页端 .sgrid）：「对手 / 我方」小牌子 + 颜色格（凑齐一套涂一格）。对方的牌子在左、自己的在右
struct SideGrid: View {
    let session: GameSession
    let seat: Int
    let mine: Bool

    var body: some View {
        let v = session.view
        let p = v?.players[safe: seat]
        let need = v?.setsToWin ?? 3
        let full = p?.fullColors ?? []
        let off = session.info?.player(seat)?.online == false
        let mp = v?.isOver == false && need > 1 && full.count == need - 1
        HStack(spacing: 6) {
            if !mine { slab(off: off, mp: mp) }
            HStack(spacing: 6) {
                ForEach(0..<max(need, 1), id: \.self) { k in
                    if k < full.count {
                        Capsule().fill(Theme.propertyColor(full[k]))
                            .overlay(Capsule().stroke(Theme.ink.opacity(0.1), lineWidth: 1).padding(-0.5))
                    } else {
                        Capsule().strokeBorder(Theme.ink.opacity(0.22), lineWidth: 1)
                    }
                }
            }
            .frame(width: 92, height: 12)
            if mine { slab(off: off, mp: mp) }
        }
        .accessibilityElement()
        .accessibilityLabel("\(mine ? "我方" : "对手")已凑齐 \(min(full.count, need)) / \(need) 套\(mp ? "，赛点" : "")\(off ? "，离线" : "")")
    }

    private func slab(off: Bool, mp: Bool) -> some View {
        Text(off ? "离线" : mp ? "赛点" : mine ? "我方" : "对手")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(off || mp ? Color.white : Theme.ink2)
            .frame(width: 28, height: 12)
            .background {
                if off { Capsule().fill(Theme.ink2) } else if mp { Capsule().fill(Theme.wineGrad) } else { Capsule().strokeBorder(Theme.ink.opacity(0.22), lineWidth: 1) }
            }
    }
}

/// 回合台（网页端 .gauge）：270° 的圆弧，缺口朝下。出牌不限时中间是 ↑ / ↓，指向该出牌的一方；有倒计时时弧条顺时针走掉、
/// 中间是秒数；缺口那一圈的点是这回合还能出几张
struct GaugeView: View {
    let session: GameSession
    let D: Double

    var body: some View {
        // 只有倒计时在走时才每 0.25 秒重画；不限时（出牌阶段）就是静止的
        Group {
            if session.clock != nil && session.view?.isOver != true {
                TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                    content(now: ctx.date)
                }
            } else {
                content(now: Date())
            }
        }
        .frame(width: D, height: D)
        .accessibilityElement()
        .accessibilityLabel(StageText.line(session))
        .accessibilityHint(session.view?.isOver == true ? "点开看结果" : "点开：更多、表情和消息")
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let v = session.view
        let over = v?.isOver == true
        let clock = over ? nil : session.clock
        let total = clock?.total ?? 0
        let leftMs = session.clockDeadline.map { max(0, $0.timeIntervalSince(now) * 1000) } ?? 0
        let hasClock = clock != nil && total > 0
        let e = hasClock ? CGFloat(1 - leftMs / total) : 0
        let actor = actorSeat(v)
        let whoMe = !over && actor == session.me
        let won = over && v?.result?.winner == session.me
        let lw = D * 0.07
        let fill: Color = over ? (won ? Theme.gold : Theme.ink.opacity(0.16)) : whoMe ? Theme.wineHi : Theme.wineHi.opacity(0.3)
        ZStack {
            GaugeArc().stroke(Theme.ink.opacity(0.07), style: StrokeStyle(lineWidth: lw, lineCap: .round))
            GaugeArc().trim(from: 0, to: max(0, 1 - e)).stroke(fill, style: StrokeStyle(lineWidth: lw, lineCap: .round))
            if over {
                let w = v?.result?.winner
                Text(w == nil ? "平" : w == session.me ? "胜" : "负")
                    .font(.system(size: D * 0.3, weight: .heavy))
                    .tracking(-0.03 * D * 0.3)
                    .foregroundStyle(Theme.ink)
                    .padding(.bottom, D * 0.06)
            } else if hasClock {
                HStack(alignment: .lastTextBaseline, spacing: D * 0.34 * 0.05) {
                    Text("\(Int((leftMs / 1000).rounded(.up)))").font(.system(size: D * 0.34, weight: .heavy).monospacedDigit())
                    Text("s").font(.system(size: D * 0.34 * 0.4, weight: .bold)).foregroundStyle(Theme.ink2)
                }
                .foregroundStyle(Theme.ink)
                .padding(.bottom, D * 0.06)
            } else {
                ArrowIcon()
                    .stroke(whoMe ? Theme.wine : over ? Theme.ink : Theme.ink2, style: StrokeStyle(lineWidth: 2.6 * D * 0.4 / 24, lineCap: .round, lineJoin: .round))
                    .frame(width: D * 0.4, height: D * 0.4)
                    .rotationEffect(.degrees(actor == session.me ? 180 : 0))
                    .padding(.bottom, D * 0.06)
            }
            if let v, !over, v.phase == "play" { dots(v, whoMe: whoMe) }
        }
        .frame(width: D, height: D)
    }

    /// 网页端 actorSeat：倒计时指向谁（拍卖时能出价的自己）；没有倒计时就是轮到谁
    private func actorSeat(_ v: GameView?) -> Int? {
        guard let c = session.clock else { return v?.activePlayer }
        if c.kind == "sale" { return session.options?.respond?.canBid == true ? session.me : session.opponent }
        return c.seat ?? v?.activePlayer
    }

    private func dots(_ v: GameView, whoMe: Bool) -> some View {
        let n = max(v.turn.max, v.rules?.playsPerTurn ?? 3)
        let base = v.rules?.playsPerTurn ?? 3
        let left = v.turn.playsLeft
        let used = n - left
        let lapsed = v.turn.lapsed ?? 0
        let sp: Double = n <= 3 ? 24 : n == 4 ? 20 : 17
        let d = D * 0.09
        return ZStack(alignment: .topLeading) {
            ForEach(0..<n, id: \.self) { k in
                let on = k < left
                let isLapsed = !on && k >= n - min(used, lapsed)
                let a = (90 - (Double(k) - Double(n - 1) / 2) * sp) * .pi / 180
                Group {
                    if on {
                        let bonus = k >= base
                        Circle()
                            .fill(whoMe ? (bonus ? Theme.goldHi : Theme.gold) : Theme.goldHi)
                            .overlay(Circle().strokeBorder(bonus ? Theme.goldDeep : .clear, lineWidth: D * 0.018))
                            .background(Circle().fill(whoMe ? Theme.gold.opacity(bonus ? 0.3 : 0.22) : .clear).padding(-D * 0.022))
                    } else if isLapsed {
                        Circle().fill(Theme.wineHi.opacity(0.3)).overlay(Circle().strokeBorder(Theme.wineHi.opacity(0.45), lineWidth: 2))
                    } else {
                        Circle().strokeBorder(Theme.ink.opacity(0.2), lineWidth: 1.5)
                    }
                }
                .frame(width: d, height: d)
                .offset(x: D * (0.5 + 0.45 * cos(a)) - d / 2, y: D * (0.5 + 0.45 * sin(a)) - d / 2)
            }
        }
        .frame(width: D, height: D, alignment: .topLeading)
    }
}

/// 回合台的弧（网页端 GAUGE_ARC = M 78.28 78.28 A 40 40 0 1 0 21.72 78.28）：从右下角逆时针经过正上方到左下角
struct GaugeArc: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let s = rect.width / 100
        p.move(to: CGPoint(x: 78.28 * s, y: 78.28 * s))
        RingShape.arc(&p, from: CGPoint(x: 78.28 * s, y: 78.28 * s), to: CGPoint(x: 21.72 * s, y: 78.28 * s), r: 40 * s, large: true, sweep: false)
        return p
    }
}

/// 网页端 ICON.arrow（24 宽的格子）：M12 20V4.5 M5.5 11L12 4.5 18.5 11
struct ArrowIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.move(to: CGPoint(x: 12 * s, y: 20 * s))
        p.addLine(to: CGPoint(x: 12 * s, y: 4.5 * s))
        p.move(to: CGPoint(x: 5.5 * s, y: 11 * s))
        p.addLine(to: CGPoint(x: 12 * s, y: 4.5 * s))
        p.addLine(to: CGPoint(x: 18.5 * s, y: 11 * s))
        return p
    }
}

// MARK: - 出牌区

struct HandLayer: View {
    let session: GameSession
    let table: TableState
    let L: TableLayout
    let hand: [Int]
    /// 桌上各项在屏幕上的外框（拖牌时看松在哪儿）
    var meBoxes: [ItemBox] = []
    var oppBoxes: [ItemBox] = []

    var body: some View {
        let H = L.hand
        let selected: Int? = { if case .card(let id) = table.sheet { return id }; return PlayFlow.pickOn(session, table) ? table.pick : nil }()
        let hw = L.hand.cards.first?.w ?? L.V.hw
        ZStack(alignment: .topLeading) {
            RingShape(cmds: L.handArc)
                .stroke(TableColors.ringHand, style: TableColors.dash)
                .allowsHitTesting(false)
            cards(H, selected: selected, hw: hw)
                .frame(width: L.V.hand.w, height: L.V.hand.h, alignment: .topLeading)
                .clipped()
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: selected)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: hand)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("我的手牌 \(hand.count) 张")
    }

    @ViewBuilder
    private func cards(_ H: HandLayout, selected: Int?, hw: Double) -> some View {
        if H.fan || hand.count < 2 {
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(hand.indices, hand)), id: \.1) { k, id in
                    if H.cards.indices.contains(k) {
                        card(id, H.cards[k], sel: selected == id, tight: H.tight)
                            .zIndex(selected == id ? 100 : Double(k))
                    }
                }
            }
        } else {
            // 扇形放不下：叠起来横着滑（每张露出 44，两头留 10）
            ScrollView(.horizontal, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(zip(hand.indices, hand)), id: \.1) { k, id in
                        if H.cards.indices.contains(k) {
                            card(id, H.cards[k], sel: selected == id, tight: true)
                                .zIndex(selected == id ? 100 : Double(k))
                        }
                    }
                }
                .frame(width: (H.cards.last.map { $0.left + $0.w } ?? 0) + 10, height: L.V.hand.h, alignment: .topLeading)
            }
        }
    }

    private func card(_ id: Int, _ c: HandCard, sel: Bool, tight: Bool) -> some View {
        let o = session.options
        let myMain = (o?.canEndTurn ?? false) && (o?.playsLeft ?? 0) > 0
        let h = o?.hand(id)
        let muted = myMain && !(h?.play != nil || h?.bank == true)
        let g = myMain ? (h?.play).map { Gain.best($0) } ?? 0 : 0
        let bets = !((h?.play?.bets ?? []).isEmpty)
        let dim = table.target != nil
        let away = table.drag?.id == id || table.dropped == id
        return CardView(cardId: id, width: c.w)
            .overlay(alignment: .topLeading) {
                if g > 0 { GainBadge(gain: g, best: bets, w: c.w, h: c.h, tight: tight) }
            }
            .shadow(color: sel ? Theme.ink.opacity(0.18) : .clear, radius: 14, y: 14)
            .opacity(away ? 0 : dim ? 0.3 : muted ? 0.55 : 1)
            .scaleEffect(sel ? 1.03 : 1, anchor: .bottom)
            .rotationEffect(.degrees(sel ? 0 : c.r), anchor: .bottom)
            .offset(x: c.left, y: c.top + (sel ? c.y - 18 : c.y))
            .onTapGesture { PlayFlow.tapHand(id, session: session, table: table) }
            .simultaneousGesture(drag(id, c))
            .onLongPressGesture(minimumDuration: 0.45, maximumDistance: 6) {
                guard table.drag == nil else { return }
                Haptics.thump()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { table.peek = PeekInfo(cardId: id) }
            }
            .accessibilityLabel(label(id, gain: g, best: bets, muted: muted))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("hand-\(id)")
            .transition(.asymmetric(insertion: .offset(y: 60).combined(with: .opacity), removal: .scale(scale: 0.5).combined(with: .opacity)))
    }

    /// 往上一拖就拿起来（横着滑不算：叠起来时是在滑手牌）
    private func drag(_ id: Int, _ c: HandCard) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { g in
                if table.drag?.id != id {
                    guard table.drag == nil, DragPlay.can(id, session: session, table: table),
                          g.translation.height < -8, abs(g.translation.height) > abs(g.translation.width) * 0.8 else { return }
                    let center = CGPoint(x: L.V.hand.x + c.left + c.w / 2, y: L.V.hand.y + c.top + c.y + c.h / 2)
                    table.pick = nil
                    table.closeZone()
                    Haptics.tap()
                    SoundFX.shared.play("tap")
                    table.drag = HandDrag(id: id, at: g.location, grab: CGSize(width: g.startLocation.x - center.x, height: g.startLocation.y - center.y), w: c.w, h: c.h)
                }
                guard var d = table.drag else { return }
                d.at = g.location
                d.tilt = max(-14, min(14, Double(g.predictedEndLocation.x - g.location.x) * 0.03))
                let t = DragPlay.target(id, at: g.location, L: L, me: meBoxes, opp: oppBoxes, session: session)
                if t != nil, t?.mark != d.target?.mark { Haptics.select() }
                d.target = t
                table.drag = d
            }
            .onEnded { _ in
                guard let d = table.drag, d.id == id else { return }
                DragPlay.drop(d, session: session, table: table)
            }
    }

    private func label(_ id: Int, gain: Int, best: Bool, muted: Bool) -> String {
        guard let c = Meta.current.card(id) else { return "" }
        var t = c.zh
        if !c.isMoney && c.value > 0 { t += "，\(c.value)M" }
        if gain > 0 { t += "，\(best ? "最高" : "")收 \(gain)M" }
        if muted { t += "，现在打不出" }
        return t
    }
}

/// 手牌上的收益标签（网页端 .gain）：左上角，字号是牌宽的 13%
struct GainBadge: View {
    let gain: Int
    let best: Bool
    let w: Double
    let h: Double
    let tight: Bool

    var body: some View {
        let fs = w * 0.13
        HStack(spacing: 0) {
            if !tight { Text(best ? "最高 " : "收 ") }
            Text("\(gain)M")
        }
        .font(.system(size: fs, weight: .heavy).monospacedDigit())
        .foregroundStyle(Color(hex: 0x795d1f))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, tight ? 5 : 7)
        .padding(.vertical, 1)
        .frame(height: fs * 1.5 + 2)
        .background(Capsule().fill(Color(hex: 0xf7f1e4)))
        .overlay(Capsule().strokeBorder(Theme.gold, lineWidth: 1.5))
        .modifier(GlowPulse())
        .offset(x: w * 0.04, y: h * 0.04)
        .allowsHitTesting(false)
    }
}

/// 收益标签外面一圈慢慢呼吸的金光（网页端 glowFade 1.8s）
struct GlowPulse: ViewModifier {
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .background(
                Capsule()
                    .stroke(Theme.goldHi, lineWidth: 1.5)
                    .shadow(color: Theme.gold.opacity(0.8), radius: 7)
                    .padding(-0.75)
                    .opacity(reduce ? 0 : on ? 0.93 : 0)
            )
            .onAppear {
                guard !reduce, !Motion.uiTest else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

/// UI 测试（截图）时不放一直循环的动画：不然 XCUITest 一直等不到界面空闲
enum Motion {
    static let uiTest = ProcessInfo.processInfo.arguments.contains("-MDTest")
}

// MARK: - 主按钮那一排

struct DockLayer: View {
    let session: GameSession
    let table: TableState
    let L: TableLayout

    var body: some View {
        let b = MainButton.state(session, table: table)
        let spin = session.busy && session.net == .open
        let picking = PlayFlow.pickOn(session, table)
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: Theme.paper, location: 0), .init(color: Theme.paper, location: 0.7), .init(color: Theme.paper.opacity(0), location: 1)],
                           startPoint: .bottom, endPoint: .top)
                .allowsHitTesting(false)
            Button {
                Haptics.tap()
                b.action()
            } label: {
                if spin { Spinner(color: b.kind == .plain ? Theme.ink : .white).frame(width: 16, height: 16) } else { Text(b.label) }
            }
            .buttonStyle(DockButtonStyle(kind: b.kind, wait: spin))
            .disabled(b.disabled)
            .frame(width: L.V.dock.w - 20, height: L.V.btn)
            .opacity(picking ? 0 : 1)
            .blur(radius: picking ? 6 : 0)
            .allowsHitTesting(!picking)
            .offset(x: 10, y: 0)
            if let r = session.options?.raise, session.options?.canEndTurn == true {
                Button {
                    PlayFlow.send(.raise, session: session, table: table)
                } label: {
                    Text("×\(r.stake)")
                        .font(.system(size: 17, weight: .heavy).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .shadow(color: Theme.goldHi.opacity(0.5), radius: 0, y: 1)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Capsule().fill(LinearGradient(stops: [.init(color: Theme.goldHi, location: 0), .init(color: Color(hex: 0xd8b867), location: 0.45), .init(color: Theme.gold, location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .background(Capsule().fill(Theme.paper).padding(-2))
                        .shadow(color: Theme.ink.opacity(0.18), radius: 8, y: 6)
                        .fixedSize()
                }
                .buttonStyle(PressScale(scale: 0.94))
                .opacity(picking ? 0 : 1)
                .blur(radius: picking ? 6 : 0)
                .allowsHitTesting(!picking)
                .position(x: L.V.dock.w / 2, y: -22 + 16)
                .accessibilityLabel("加注到 ×\(r.stake)")
            }
        }
        .animation(.easeOut(duration: 0.2), value: picking)
    }
}

/// 网页端 .dock .btn：52 高的胶囊，17 号半粗、字距 -0.01em；不能点时浅灰底灰字（不是半透明）
struct DockButtonStyle: ButtonStyle {
    let kind: WebButtonStyle.Kind
    var wait = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .tracking(-0.17)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(enabled ? fg : Theme.ink2)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(enabled ? bg(pressed) : AnyShapeStyle(Theme.mist)))
            .contentShape(Capsule())
            .scaleEffect(pressed ? 0.97 : 1)
            .opacity(wait ? 0.75 : 1)
            .animation(.easeOut(duration: 0.16), value: pressed)
    }

    private var fg: Color {
        switch kind {
        case .primary, .alert: return .white
        case .plain, .gold: return Theme.ink
        }
    }

    private func bg(_ pressed: Bool) -> AnyShapeStyle {
        switch kind {
        case .primary: return AnyShapeStyle(pressed ? Theme.wineDown : Theme.wine)
        case .alert: return AnyShapeStyle(Theme.wineGrad)
        case .plain: return AnyShapeStyle(pressed ? Theme.mist2 : Theme.mist)
        case .gold: return AnyShapeStyle(Theme.goldFace)
        }
    }
}

// MARK: - 倍率弧（网页端 pickHTML + layoutPick）

/// 收租卡的倍率弧：五个按钮（×1 酒红直接打出，×2–×5 金色赌一把）沿一段往上拱的圆弧排开，底下垫一条同心的白色弧形底；
/// 取消在拱顶上面（盖着选中的那张），「存进银行」在拱下面
struct PickArc: View {
    let session: GameSession
    let table: TableState
    let id: Int
    let W: Double

    struct Geo {
        let bw = 64.0, bh = 40.0, pad = 6.0, xs = 44.0
        let C: Double, R: Double, ay: Double, cx: Double, cy: Double, amax: Double, ae: Double, bottom: Double, bankY: Double
        init(W: Double, bank: Bool) {
            C = min(W - 8, 430)
            let sg = C * 0.15
            R = (C * C / 4 + sg * sg) / (2 * sg)
            let top = xs + 10
            ay = top + pad + bh / 2
            cx = W / 2
            cy = ay + R
            amax = asin((C / 2 - bw / 2 - pad) / R)
            ae = amax + (bw / 2 + pad - bh / 2 - pad) / R
            bankY = ay + bh / 2 + pad + 10
            bottom = max(cy - R * cos(amax) + bh / 2 + pad, bankY + (bank ? 40 : 0)).rounded()
        }
        func at(_ a: Double) -> CGPoint { CGPoint(x: cx + R * sin(a), y: cy - R * cos(a)) }
    }

    @MainActor static func height(_ s: GameSession, id: Int, W: Double) -> Double {
        Geo(W: W, bank: s.options?.hand(id)?.bank == true).bottom
    }

    var body: some View {
        let h = session.options?.hand(id)
        let p = h?.play
        let bets = p?.bets ?? []
        let g = Geo(W: W, bank: h?.bank == true)
        let gain = p.map { Gain.of($0) } ?? 0
        ZStack(alignment: .topLeading) {
            BandArc(geo: g)
                .stroke(Color.white.opacity(0.92), style: StrokeStyle(lineWidth: g.bh + g.pad * 2, lineCap: .round))
                .shadow(color: Theme.ink.opacity(0.12), radius: 7, y: 6)
                .allowsHitTesting(false)
            ForEach(1...5, id: \.self) { m in
                let ok = m == 1 ? p != nil : bets.contains(m)
                let a = g.amax * Double(m - 3) / 2
                Button {
                    Haptics.thump()
                    PlayFlow.pickPlay(id, m, session: session, table: table)
                } label: {
                    PickChip(m: m, ok: ok)
                }
                .buttonStyle(PressScale(scale: 0.92))
                .disabled(!ok)
                .frame(width: g.bw, height: g.bh)
                .rotationEffect(.radians(a))
                .position(g.at(a))
                .accessibilityLabel(m == 1 ? "打出 ×1\(gain > 0 ? "，收 \(gain)M" : "")" : "赌一把 ×\(m)\(gain > 0 ? "，押中收 \(gain * m)M，不中作废" : "")")
            }
            if h?.bank == true, let c = Meta.current.card(id) {
                Button {
                    Haptics.thump()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { table.pick = nil }
                    PlayFlow.send(.bank(id), session: session, table: table)
                } label: {
                    Text("存进银行 \(c.value)M")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(Capsule().fill(Theme.ink))
                        .shadow(color: Theme.ink.opacity(0.18), radius: 8, y: 6)
                }
                .buttonStyle(PressScale(scale: 0.95))
                .position(x: g.cx, y: g.bankY + 20)
            }
            Button {
                Haptics.tap()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { table.pick = nil }
            } label: {
                ZStack {
                    Circle().fill(Color.white.opacity(0.95))
                        .shadow(color: Theme.ink.opacity(0.1), radius: 6, y: 4)
                        .overlay(Circle().stroke(Theme.ink.opacity(0.06), lineWidth: 1).padding(-0.5))
                    CrossIcon().stroke(Theme.ink2, style: StrokeStyle(lineWidth: 2.4 * 18 / 24, lineCap: .round)).frame(width: 18, height: 18)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(PressScale(scale: 0.92))
            .position(x: g.cx, y: 22)
            .accessibilityLabel("取消")
        }
    }
}

/// 倍率弧下面那条同心的弧形底
struct BandArc: Shape {
    let geo: PickArc.Geo
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let a = geo.at(-geo.ae)
        p.move(to: a)
        RingShape.arc(&p, from: a, to: geo.at(geo.ae), r: geo.R, large: false, sweep: true)
        return p
    }
}

/// 倍率按钮（64×40 的胶囊）：×1 酒红底白字；×2–×5 金底黑字；不能押的淡灰
struct PickChip: View {
    let m: Int
    let ok: Bool

    var body: some View {
        Text("×\(m)")
            .font(.system(size: 17, weight: .heavy).monospacedDigit())
            .tracking(-0.17)
            .foregroundStyle(!ok ? Theme.ink3 : m == 1 ? .white : Theme.ink)
            .frame(width: 64, height: 40)
            .background {
                if !ok {
                    Capsule().fill(Theme.ink.opacity(0.04))
                } else if m == 1 {
                    Capsule().fill(Theme.wineGrad).overlay(Capsule().strokeBorder(Theme.ink.opacity(0.08), lineWidth: 1.2))
                } else {
                    Capsule().fill(LinearGradient(stops: [.init(color: Theme.goldHi, location: 0), .init(color: Color(hex: 0xd8b867), location: 0.45), .init(color: Theme.gold, location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Capsule().strokeBorder(Color(red: 138 / 255, green: 106 / 255, blue: 34 / 255).opacity(0.25), lineWidth: 1.2))
                }
            }
    }
}

/// 网页端取消图标（24 宽）：M6 6l12 12M18 6 6 18
struct CrossIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        p.move(to: CGPoint(x: 6 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 18 * s, y: 18 * s))
        p.move(to: CGPoint(x: 18 * s, y: 6 * s)); p.addLine(to: CGPoint(x: 6 * s, y: 18 * s))
        return p
    }
}

// MARK: - 选目标时的样子

/// 选目标时一项的样子（网页端 setHTML 里的 pick / dim）：按组选时能选的那组亮、别的淡；按张选时含能选那张的组不淡，那张透出酒红的光
struct TargetLook: Equatable {
    var pick = false
    var dim = false
    var cards: Set<Int> = []

    @MainActor static func of(_ e: TableEntry, _ t: TargetMode, seat: Int) -> TargetLook {
        switch e.kind {
        case .bank: return TargetLook()
        case .loose: return TargetLook(dim: true)
        case .set:
            guard let s = e.set else { return TargetLook() }
            if t.bySet {
                let ok = t.valid.contains(s.id) && t.owner == seat
                return TargetLook(pick: ok, dim: !ok)
            }
            var cards = Set<Int>()
            for id in e.ids where (t.owner == seat && t.valid.contains(id)) || t.give == id { cards.insert(id) }
            let has = (t.owner == seat && e.ids.contains { t.valid.contains($0) }) || (t.give.map { e.ids.contains($0) } ?? false)
            return TargetLook(pick: false, dim: !has, cards: cards)
        }
    }
}

/// 能选的那一组：牌叠下面一圈酒红的光，慢慢呼吸（网页端 .set.pick .stack 的 box-shadow 和 ::after 动画）
struct PickGlow: View {
    let corner: Double
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(Color.white)
            .shadow(color: Theme.wine.opacity(0.32), radius: 8, y: 6)
            .shadow(color: Theme.wine.opacity(on ? 0.6 : 0), radius: 13, y: 8)
            .onAppear {
                guard !reduce, !Motion.uiTest else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true }
            }
    }
}
