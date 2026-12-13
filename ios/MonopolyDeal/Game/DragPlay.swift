import SwiftUI
import DealCore

// 拖牌出牌（网页端 dragDrops / targetAt）：手牌往上一拖就拿起来，贴着手指走；拖到自己的银行 = 存进银行；
// 地产拖到桌上 = 打出（拖到某一组上就归进那一组）；钱拖到桌上 = 存银行；行动牌拖到桌上 = 打出——
// 要选目标的进选目标（松手在某一组上就直接选那一组），要选颜色 / 叠翻倍 / 赌一把的打开面板；松在别处弹回手里

struct HandDrag: Equatable {
    var id: Int
    /// 手指在屏幕上的位置
    var at: CGPoint
    /// 手指相对牌中心的偏移（拿起来时按住的那个位置）
    var grab: CGSize
    var w: Double
    var h: Double
    /// 按横向速度微微倾斜（度）
    var tilt: Double = 0
    var target: DropTarget?
}

struct DropTarget: Equatable {
    enum Kind: Equatable { case bank, property, action }
    var kind: Kind
    var hint: String
    /// 亮起来的地方："zone:me" / "zone:opp" / "item:me:<组>" / "item:opp:<组>"
    var mark: String
    var color: String? = nil
    var setId: Int? = nil
    /// 松手在某一组上（行动牌）：(座位, 组)
    var onSet: Int? = nil
    var onSeat: Int? = nil
}

/// 桌上每一项在屏幕上的外框（网页端 getBoundingClientRect：转过的框取外接矩形；对方那块整块转了 180°）
struct ItemBox {
    let entry: TableEntry
    let rect: CGRect
    let seat: Int
    let key: String

    static func boxes(_ z: ZoneLayout, entries: [TableEntry], seat: Int, key: String) -> [ItemBox] {
        let R = z.rect
        return z.items.compactMap { (it: PlacedItem) -> ItemBox? in
            guard entries.indices.contains(it.index) else { return nil }
            let c = cos(it.ar), s = sin(it.ar)
            // 绕上沿正中转 ar，再平移到 (x, y)
            let corners: [(Double, Double)] = [(0, 0), (it.w, 0), (it.w, it.h), (0, it.h)]
            let pts = corners.map { (pt: (Double, Double)) -> CGPoint in
                let dx = pt.0 - it.w / 2, dy = pt.1
                let lx = it.x + it.w / 2 + dx * c - dy * s
                let ly = it.y + dx * s + dy * c
                return z.inv ? CGPoint(x: R.x + R.w - lx, y: R.y + R.h - ly) : CGPoint(x: R.x + lx, y: R.y + ly)
            }
            let xs = pts.map(\.x), ys = pts.map(\.y)
            let rect = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
            return ItemBox(entry: entries[it.index], rect: rect, seat: seat, key: key)
        }
    }
}

@MainActor
enum DragPlay {
    /// 能不能拖（网页端 canDrag）：自己出牌阶段、没在选目标、没开面板、这张能打或能存
    static func can(_ id: Int, session: GameSession, table: TableState) -> Bool {
        guard !session.busy, table.target == nil, table.sheet == nil, let o = session.options, o.canEndTurn, o.playsLeft > 0,
              let h = o.hand(id) else { return false }
        return h.play != nil || h.bank
    }

    /// 松手会发生什么（网页端 targetAt）；nil = 弹回手里
    static func target(_ id: Int, at p: CGPoint, L: TableLayout, me: [ItemBox], opp: [ItemBox], session: GameSession) -> DropTarget? {
        guard let h = session.options?.hand(id), let c = Meta.current.card(id) else { return nil }
        if p.y > L.V.hand.y + 6 { return nil }
        let m = Meta.current
        let bank = me.first { $0.entry.kind == .bank }
        let bankHint = DropTarget(kind: .bank, hint: "松手：存进银行 \(c.value)M", mark: bank.map { "item:me:\($0.entry.id)" } ?? "zone:me")
        if h.bank, let b = bank, b.rect.insetBy(dx: -14, dy: -14).contains(p) { return bankHint }
        let play = h.play
        if let play, play.kind == "property" {
            let cols = play.colors ?? []
            if let box = me.first(where: { b in b.entry.kind == .set && b.rect.insetBy(dx: -6, dy: -6).contains(p) && cols.contains { $0.color == b.entry.set?.color } }),
               let s = box.entry.set, let k = cols.first(where: { $0.color == s.color }) {
                return DropTarget(kind: .property, hint: "松手：归进\(m.colorName(k.color))", mark: "item:me:\(box.entry.id)",
                                  color: k.color, setId: (k.setIds ?? []).contains(s.id) ? s.id : nil)
            }
            let one = cols.count == 1 ? cols[0].color : nil
            return DropTarget(kind: .property, hint: one.map { "松手：打出\(m.colorName($0))地产" } ?? "松手：选颜色打出", mark: "zone:me", color: one)
        }
        if c.isMoney { return h.bank ? bankHint : nil }
        if let play {
            let own = play.kind == "house" || play.kind == "hotel"
            let ok: [Int]? = own ? play.setIds : ["dealBreaker", "liquidation", "slyDeal"].contains(play.kind) ? play.targets : nil
            if let ok, let box = (own ? me : opp).first(where: { $0.entry.kind == .set && $0.rect.insetBy(dx: -4, dy: -4).contains(p) }), let s = box.entry.set {
                let hit = play.kind == "slyDeal" ? s.cards.contains { ok.contains($0) } : ok.contains(s.id)
                if hit {
                    let k = m.colorName(s.color)
                    let what = own ? "盖在\(k)上" : play.kind == "slyDeal" ? "从\(k)里拿一张" : "\(play.kind == "dealBreaker" ? "抢走" : "清算")整套\(k)"
                    return DropTarget(kind: .action, hint: "松手：\(what)", mark: "item:\(own ? "me" : "opp"):\(box.entry.id)", onSet: s.id, onSeat: box.seat)
                }
            }
            return DropTarget(kind: .action, hint: needsMore(play, session: session) ? "松手：选择打法" : "松手：打出「\(c.zh)」", mark: own ? "zone:me" : "zone:opp")
        }
        return nil
    }

    /// 行动牌松手后还要不要再选点什么（目标、颜色、翻倍、赌一把）
    static func needsMore(_ p: PlayOption, session: GameSession) -> Bool {
        let cols = p.colors ?? []
        if p.kind == "rent", session.view?.players[safe: session.me]?.boost != nil, !cols.contains(where: { ($0.boost ?? 0) > 1 }) { return true }
        switch p.kind {
        case "passGo", "bankruptcy", "hugeWin": return false
        case "debtCollector", "birthday": return !(p.bets ?? []).isEmpty
        case "house", "hotel": return (p.setIds ?? []).count != 1
        case "rent": return cols.count != 1 || (p.maxDoubles ?? 0) > 0 || !(p.bets ?? []).isEmpty
        default: return true
        }
    }

    /// 松手（网页端 drop）
    static func drop(_ d: HandDrag, session: GameSession, table: TableState) {
        let id = d.id
        guard let t = d.target, let h = session.options?.hand(id) else { springBack(table); return }
        var a: GameAction? = nil
        var next: (() -> Void)? = nil
        switch t.kind {
        case .bank:
            a = .bank(id)
        case .property:
            if let col = t.color { a = .property(id, color: col, setId: t.setId) } else { next = { table.open(.card(id)) } }
        case .action:
            guard let p = h.play else { break }
            if needsMore(p, session: session) {
                if ["slyDeal", "forcedDeal", "dealBreaker", "liquidation", "house", "hotel"].contains(p.kind) {
                    next = {
                        PlayFlow.startTarget(id, session: session, table: table)
                        // 松手在某一组上：直接按点那一组处理
                        if let sid = t.onSet, let seat = t.onSeat, let s = session.view?.players[safe: seat]?.sets.first(where: { $0.id == sid }) {
                            PlayFlow.tapSet(s, loose: false, seat: seat, session: session, table: table)
                        }
                    }
                } else if p.kind == "rent" {
                    next = { withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { table.pick = id } }
                } else {
                    next = { table.open(.card(id)) }
                }
            } else if p.kind == "house" || p.kind == "hotel", let sid = p.setIds?.first {
                a = GameAction(type: "PLAY_ACTION", cardId: id, setId: sid)
            } else if p.kind == "rent", let col = p.colors?.first?.color {
                a = GameAction(type: "PLAY_ACTION", cardId: id, color: col)
            } else {
                a = .action(id)
            }
        }
        guard let a else { springBack(table); next?(); return }
        // 直接出牌：这张先别回到手里，等服务器结果（局面更新后就不在手里了）
        Haptics.thump()
        table.dropped = id
        withAnimation(.easeOut(duration: 0.18)) { table.drag = nil }
        PlayFlow.send(a, session: session, table: table)
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if table.dropped == id { withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { table.dropped = nil } }
        }
    }

    static func springBack(_ table: TableState) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { table.drag = nil }
    }
}

/// 拖着的那张牌（浮在最上面，贴着手指，放大一点、按横向速度倾斜）
struct DragGhost: View {
    let d: HandDrag
    var body: some View {
        CardView(cardId: d.id, width: d.w)
            .shadow(color: Theme.ink.opacity(0.26), radius: 24, y: 24)
            .scaleEffect(1.08)
            .rotationEffect(.degrees(d.tilt))
            .position(x: d.at.x - d.grab.width, y: d.at.y - d.grab.height)
            .allowsHitTesting(false)
    }
}

// MARK: - 长按放大（网页端 peek）

/// 长按任意一张牌：放大看清楚（安全区正中，宽 72% 最多 320），四周暗下来；松手或点一下收回
struct PeekInfo: Equatable, Identifiable {
    let id = UUID()
    let cardId: Int
    var asColor: String? = nil
}

struct PeekLayer: View {
    let table: TableState
    var body: some View {
        if let p = table.peek {
            GeometryReader { outer in
                let safe = outer.safeAreaInsets
                GeometryReader { g in
                    let w = min((g.size.width - safe.leading - safe.trailing) * 0.72, 320)
                    let h = w / Theme.cardRatio
                    ZStack(alignment: .topLeading) {
                        Theme.ink.opacity(0.38)
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                        CardView(cardId: p.cardId, width: w, asColor: p.asColor)
                            .shadow(color: Theme.ink.opacity(0.28), radius: 30, y: 30)
                            .position(x: safe.leading + (g.size.width - safe.leading - safe.trailing) / 2, y: max(60, (g.size.height - h) / 2) + h / 2)
                            .onTapGesture { close() }
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                    .frame(width: g.size.width, height: g.size.height)
                }
                .ignoresSafeArea()
            }
            .transition(.opacity)
            .id(p.id)
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.2)) { table.peek = nil }
    }
}
