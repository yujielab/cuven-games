import Foundation

// 牌桌几何：照网页端 monopoly-deal.html 的 layoutArcs / layoutMid / layoutHand / drawArc / drawHandArc / oppLift / oppFit /
// 竖向 flex 一行行搬过来（DOM 量的尺寸换成按 CSS 算的）。先在 JS 里对着浏览器核对过，这里和 JS 版逐项对得上（见测试）。
// 坐标：整个屏幕（含安全区）左上角是 (0, 0)，向下为正，单位 pt（= CSS px）。

public enum TableKit {
    public static let arcRise = 0.25, arcBend = 0.12, arcTop = 9.0, arcCap = 18.0, arcOut = 0.2
    public static let fitGap = 4.0, fitGapMax = 24.0, fitWcap = 160.0
    public static let zc = 4.0, zmax = 6.0, warp = 0.45
    public static let fanMax = 22.0, fanPer = 5.5, fanMin = 6.0, fanStep = 34.0, fanOut = 0.2
}

public struct TPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct TRect: Equatable, Sendable {
    public var x: Double, y: Double, w: Double, h: Double
    public init(x: Double, y: Double, w: Double, h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
    public var maxY: Double { y + h }
    public var maxX: Double { x + w }
}

public struct TInsets: Equatable, Sendable {
    public var t: Double, r: Double, b: Double, l: Double
    public init(t: Double, r: Double, b: Double, l: Double) { self.t = t; self.r = r; self.b = b; self.l = l }
}

/// 画圆环的路径（和网页端 SVG path 的命令一一对应；arc 是 SVG 的端点式圆弧）
public enum PathCmd: Equatable, Sendable {
    case move(Double, Double)
    case line(Double, Double)
    case arc(r: Double, large: Bool, sweep: Bool, x: Double, y: Double)
    case close

    /// SVG 写法（数字一位小数，和网页端 toFixed(1) 一样），测试和调试用
    public static func svg(_ cmds: [PathCmd]) -> String {
        func f(_ v: Double) -> String { String(format: "%.1f", v) }
        return cmds.map { c -> String in
            switch c {
            case .move(let x, let y): return "M\(f(x)),\(f(y))"
            case .line(let x, let y): return "L\(f(x)),\(f(y))"
            case .arc(let r, let large, let sweep, let x, let y): return "A\(f(r)),\(f(r)) 0 \(large ? 1 : 0) \(sweep ? 1 : 0) \(f(x)),\(f(y))"
            case .close: return "Z"
            }
        }.joined(separator: " ")
    }
}

public struct ArcGeom: Equatable, Sendable {
    public var phi: Double, R1: Double, R2: Double, Hb: Double, cx: Double, cy: Double, W: Double, H: Double
}

@inline(__always) func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { max(lo, min(hi, v)) }

/// 网页端 arcGeom：W×H 的块里一段圆环——外弧顶离块上沿 2，两头比正中低 s；Hb 是圆环的厚度
public func arcGeom(_ W: Double, _ H: Double, ext: Double = 0, drop: Double = .infinity) -> ArcGeom {
    let m = 2.0
    let s = max(6, min(W * TableKit.arcBend, H * max(0.12, min(TableKit.arcRise, 0.14 + (H - 130) / 800))))
    let R1 = ((W / 2) * (W / 2) + s * s) / (2 * s)
    let phi = asin(min(0.9, (W / 2 + ext) / R1))
    let c = 1 - cos(phi)
    let X = W / 2 + max(0, ext - 16)
    let byDrop = drop.isFinite ? R1 - hypot(X, max(0, R1 + 2 * m - H - drop)) : Double.infinity
    let Hb = max(40, min((H - 2 * m - R1 * c) / (1 - c), byDrop, R1 - W / 2 - ext - 60))
    return ArcGeom(phi: phi, R1: R1, R2: R1 - Hb, Hb: Hb, cx: W / 2, cy: m + R1, W: W, H: H)
}

public struct FanGeom: Equatable, Sendable {
    public var step: Double, th: Double, R: Double, k: Double, lean: Double
}

/// 网页端 fanFor：n 张手牌排成扇形（最外那张转 A 度），放不下先收小扇形，收到 FAN.min 还不行返回 nil（叠起来横着滑）
public func fanFor(n: Int, hw: Double, hh: Double, cw: Double, pad: Double, hardL: Bool, hardR: Bool) -> FanGeom? {
    let rad = Double.pi / 180
    func swing(_ A: Double) -> Double { hh * sin(A * rad) - hw / 2 * (1 - cos(A * rad)) }
    var A = min(TableKit.fanMax, max(TableKit.fanMin, TableKit.fanPer * Double(n - 1)))
    while A >= TableKit.fanMin {
        let room = cw + Double((hardL ? 0 : 1) + (hardR ? 0 : 1)) * TableKit.fanOut * hw - 2 * swing(A) - (hardL ? 4 : 0) - (hardR ? 4 : 0)
        let step = min(hw + 8, (room - hw) / Double(n - 1))
        let corner = hw / 2 * sin(A * rad)
        if step < TableKit.fanStep || corner > pad - 6 { A -= 1; continue }
        let th = 2 * A / Double(n - 1)
        let R = step / (th * rad)
        let dip = R * (1 - cos(A * rad))
        return FanGeom(step: step, th: th, R: R, k: min(1, (pad - 2 - corner) / dip), lean: swing(A))
    }
    return nil
}

// MARK: - 输入

public enum ItemKind: String, Sendable { case bank, set }

/// 地产区这一排的一项：银行（n = 显示的张数，最多 5）或一组地产（n = 这一叠的张数，含房屋旅馆）。
/// capW：说明文字完整时的宽（min-width 60 算进去），capWT：收短（.tight）以后的宽
public struct ItemInput: Equatable, Sendable {
    public var kind: ItemKind
    public var n: Int
    public var capW: Double
    public var capWT: Double
    public init(kind: ItemKind, n: Int, capW: Double, capWT: Double) { self.kind = kind; self.n = n; self.capW = capW; self.capWT = capWT }
}

public struct SideInput: Equatable, Sendable {
    public var items: [ItemInput]
    /// 手牌张数那个小牌子的宽、高
    public var zcW: Double
    public var zcH: Double
    public init(items: [ItemInput], zcW: Double, zcH: Double) { self.items = items; self.zcW = zcW; self.zcH = zcH }
}

public struct TableInput: Equatable, Sendable {
    public var W: Double, H: Double
    public var safe: TInsets
    public var ratio: Double
    public var me: SideInput
    public var opp: SideInput
    public var handN: Int
    public var stake: Int
    /// 本局倍率牌子（对方外弧外面）的宽、高；stake > 1 时才有
    public var stakeW: Double = 0, stakeH: Double = 22
    /// 展开的 Duo / 横屏宽屏：分成左右两栏（左栏牌桌，右栏手牌和主按钮），中间空出 28 的折痕
    public var split = false
    /// 用户滑过的弧形轨道（放不下时）：第一项中心的角度。nil：按「离整排正中最近的一组正对中线」
    public var scrollMe: Double? = nil
    public var scrollOpp: Double? = nil
    /// 选目标时：能选的那一项（原来顺序里的位置）转到正对中线（放不下滑着看时）
    public var focusMe: Int? = nil
    public var focusOpp: Int? = nil
    /// 刚多出牌的那一组（打出 / 抢来）：看不见就转到正对中线
    public var freshMe: Int? = nil
    public var freshOpp: Int? = nil
    /// 拉开的那一块（"me" / "opp"）和拉开了多少：这一块往中间那一排长高，每叠摊开（网页端 S.zoneOpen）
    public var openKey: String? = nil
    public var openX: Double = 0
    public init(W: Double, H: Double, safe: TInsets, ratio: Double, me: SideInput, opp: SideInput, handN: Int, stake: Int) {
        self.W = W; self.H = H; self.safe = safe; self.ratio = ratio; self.me = me; self.opp = opp; self.handN = handN; self.stake = stake
    }
}

// MARK: - 输出

public struct ZonePocket: Equatable, Sendable { public var yb: Double, yt: Double, ybar: Double, hw: Double, top0: Double }
public struct ZonePetal: Equatable, Sendable { public var cy: Double, rU: Double, Ra: Double, Rout: Double, Rin: Double, pitch: Double, th: Double, len: Double }

/// 排好的一项（块里的坐标；对方那块整块再转 180°）：(x, y) 是这一项上沿正中减半宽（CSS translate），绕上沿正中转 ar 弧度。
/// 里面：说明在顶上（18 高），下面隔 4 是牌叠（stW × stH，水平居中）；quad 是牌叠投影后的四个角（相对牌叠左上角）
public struct PlacedItem: Equatable, Sendable {
    public var kind: ItemKind
    /// 在原来顺序里的位置（银行、各组地产、散落建筑）
    public var index: Int
    public var x: Double, y: Double, ar: Double
    public var w: Double, h: Double
    public var stW: Double, stH: Double
    public var quad: [TPoint]
    public var tight: Bool
}

public struct ZoneCount: Equatable, Sendable { public var left: Double, top: Double, rot: Double, w: Double, h: Double }

public struct ZoneLayout: Equatable, Sendable {
    public var inv: Bool
    /// 这一块在屏幕上的位置（对方那块在这个框里转 180°）
    public var rect: TRect
    public var W: Double, H: Double
    public var g: ArcGeom
    public var petal: ZonePetal?
    public var pocket: ZonePocket?
    public var items: [PlacedItem] = []
    public var zcount: ZoneCount?
    /// 拉把（块里坐标）
    public var grip: TRect
    public var gripIdle: Bool
    public var ext: Double
    public var arcPath: [PathCmd] = []
    /// 放不下滑着看时（花瓣）只露出正中那几组：块里的多边形
    public var clip: [TPoint]?
    public var tw: Double = 0, th: Double = 0
    public var range: (lo: Double, hi: Double)? = nil
    public var a0: Double = 0
    public var rel: [Double] = []
    public var Ra: Double = 0
    /// 排牌用的圆心 y（花瓣时是花瓣的圆心）
    public var cy: Double = 0
    /// 本局倍率牌子（块里坐标的左上角、弯的半径）
    public var stakeAt: TPoint?
    public var stakeR: Double = 0
    /// 一叠里每张错开多少（收起时 4，拉开时跟着摊开）
    public var zstep: Double = TableKit.zc
    /// 拉开了多少（0：收起）
    public var openX: Double = 0
    /// 最高那叠几张（拉把要不要显示、能拉多开）
    public var maxN: Int = 1

    public static func == (a: ZoneLayout, b: ZoneLayout) -> Bool {
        a.rect == b.rect && a.items == b.items && a.zcount == b.zcount && a.arcPath == b.arcPath && a.tw == b.tw
    }
}

public struct HandCard: Equatable, Sendable { public var left: Double, top: Double, w: Double, h: Double, r: Double, y: Double }
public struct HandLayout: Equatable, Sendable { public var cards: [HandCard], step: Double, fan: Bool, tight: Bool }

public struct MidSide: Equatable, Sendable { public var left: Double, top: Double, scale: Double, w: Double, h: Double }
public struct MidLayout: Equatable, Sendable {
    /// 回合台（中间一排里的坐标）
    public var stageLeft: Double, stageTop: Double, D: Double
    public var sideOpp: MidSide, sideMe: MidSide
    public var top: Double, bot: Double
    var grew: Bool
    public var cramp: Bool
}

public struct VRects: Equatable, Sendable {
    public var top: TRect, bar: TRect, opp: TRect, mid: TRect, me: TRect, hand: TRect, dock: TRect
    /// 牌桌那一栏（手机上是整个屏幕宽）：弧两头能伸到哪、中间一排两边到哪
    public var pane: TRect
    /// 手牌卡宽、手牌下面的留白、上面的留白
    public var hw: Double, hb: Double, hpad: Double
    /// 主按钮高
    public var btn: Double
}

public struct TableLayout: Equatable, Sendable {
    public var V: VRects
    public var hand: HandLayout
    public var opp: ZoneLayout
    public var me: ZoneLayout
    public var mid: MidLayout
    public var handArc: [PathCmd]
    /// 迭代收敛后的 --oup / --zcut / --mfl（调试用）
    public var oup: Double, zcut: Double, mfl: Double

    public static func compute(_ inp: TableInput) -> TableLayout { TableEngine(inp).run() }
}

// MARK: - 引擎

struct CSSVals {
    var mh: Double, hw: Double, minOpp: Double, minMe: Double, btn: Double, gap: Double, gpl: Double, gpr: Double
}

final class TableEngine {
    let inp: TableInput
    var css: CSSVals
    var oup = 0.0, zcut = 0.0, mfl = 0.0
    var zoneTh: [String: Double] = [:]
    var arcScroll: [String: Double] = [:]
    var oppFitN = 0, midFloorN = 0
    var oppLiftDone = false
    /// 收起的排版算好以后，再按拉开的那一块排最后一遍
    var openPass = false

    init(_ inp: TableInput) {
        self.inp = inp
        let VW = inp.W, VH = inp.H
        let short720 = VH <= 720, short620 = VH <= 620, short480 = VH <= 480
        css = CSSVals(
            mh: short620 ? 56 : short720 ? 64 : clamp(VH * 0.09, 60, 88),
            hw: short620 ? clamp(min(VW * 0.18, VH * 0.13), 52, 76) : short720 ? clamp(min(VW * 0.16, VH * 0.09), 48, 72) : clamp(min(VW * 0.205, VH * 0.105), 56, 100),
            minOpp: short480 ? 146 : short720 ? 129 : 150,
            minMe: short480 ? 142 : short720 ? 125 : 150,
            btn: short720 ? 48 : 52,
            gap: 6,
            gpl: max(10, inp.safe.l), gpr: max(10, inp.safe.r))
        if inp.split { css.hw = clamp(VH * 0.11, 56, 84) }
    }

    func run() -> TableLayout {
        var out = onePass()
        for _ in 0..<12 {
            if out.mid.grew || oppLift(out) || oppFit(out) { out = onePass(); continue }
            break
        }
        if inp.openKey != nil, inp.openX > 0.5 {
            openPass = true
            midFloorN = 3
            out = onePass()
        }
        return out
    }

    func onePass() -> TableLayout {
        let V = vertical()
        let H = layoutHand(V)
        let opp = zoneLayout(V, H, key: "opp")
        let me = zoneLayout(V, H, key: "me")
        let mid = layoutMid(V, opp: opp, me: me)
        return TableLayout(V: V, hand: H, opp: opp, me: me, mid: mid, handArc: drawHandArc(V, me: me), oup: oup, zcut: zcut, mfl: mfl)
    }

    // 竖向 flex：顶栏 → 对方地产区（margin-top: -oup）→ 中间一排 → 自己的地产区 → 手牌（margin-top: -14）→ 主按钮
    func vertical() -> VRects {
        if inp.split { return verticalSplit() }
        let VW = inp.W, VH = inp.H, safe = inp.safe
        let hpad = 24.0
        let hw = css.hw
        let hb = 8 + hw * 0.26
        let handH = hw / inp.ratio + hpad + hb
        let top = TRect(x: 0, y: safe.t + 6, w: VW, h: 50)
        let midH = css.mh + oup + zcut + mfl
        let dockH = css.btn + safe.b + 6
        let fixed = top.y + top.h + midH + (handH - 14) + dockH + 5 * css.gap
        let free = VH - fixed + oup
        let zh = max(free / 2, 0)
        let zOpp = max(css.minOpp, zh), zMe = max(css.minMe, zh)
        let x = css.gpl, w = VW - css.gpl - css.gpr
        var y = top.y + top.h + css.gap - oup
        var opp = TRect(x: x, y: y, w: w, h: zOpp)
        y += zOpp + css.gap
        let mid = TRect(x: x, y: y, w: w, h: midH)
        y += midH + css.gap
        var me = TRect(x: x, y: y, w: w, h: zMe)
        y += zMe + css.gap - 14
        if openPass {
            // 拉开：对方那块往下长（margin-bottom: -x），自己这块往上长（margin-top: -x），后面的不动
            if inp.openKey == "opp" { opp.h += inp.openX }
            if inp.openKey == "me" { me.y -= inp.openX; me.h += inp.openX }
        }
        // 出牌区、主按钮那一排：两边到安全区边上（网页端 margin: … calc(var(--safe-r) - var(--gpr)) … calc(var(--safe-l) - var(--gpl))）
        let hand = TRect(x: safe.l, y: y, w: VW - safe.l - safe.r, h: handH)
        let dock = TRect(x: safe.l, y: max(y + handH + css.gap, VH - dockH), w: VW - safe.l - safe.r, h: dockH)
        var bar = TRect(x: css.gpl, y: top.y + 3, w: VW - css.gpl - css.gpr, h: 44)
        if bar.w > 460 { bar.x = css.gpl + (bar.w - 460) / 2; bar.w = 460 }
        return VRects(top: top, bar: bar, opp: opp, mid: mid, me: me, hand: hand, dock: dock, pane: TRect(x: 0, y: 0, w: VW, h: VH),
                      hw: hw, hb: hb, hpad: hpad, btn: css.btn)
    }

    /// 两栏：左栏顶栏 → 对方地产区 → 中间一排 → 自己的地产区（底下留安全区 + 14）；右栏手牌和主按钮贴底
    func verticalSplit() -> VRects {
        let VW = inp.W, VH = inp.H, safe = inp.safe
        let fold = 28.0
        let paneW = (VW - css.gpl - css.gpr - fold) / 2
        let lx = css.gpl, rx = css.gpl + paneW + fold
        let hpad = 24.0
        let hw = css.hw
        let hb = 8 + hw * 0.26
        let handH = hw / inp.ratio + hpad + hb
        let top = TRect(x: lx, y: safe.t + 6, w: paneW, h: 50)
        let midH = css.mh + oup + zcut + mfl
        let fixed = top.y + top.h + midH + 3 * css.gap + safe.b + 14
        let free = VH - fixed + oup
        let zh = max(free / 2, 0)
        let zOpp = max(css.minOpp, zh), zMe = max(css.minMe, zh)
        var y = top.y + top.h + css.gap - oup
        var opp = TRect(x: lx, y: y, w: paneW, h: zOpp)
        y += zOpp + css.gap
        let mid = TRect(x: lx, y: y, w: paneW, h: midH)
        y += midH + css.gap
        var me = TRect(x: lx, y: y, w: paneW, h: zMe)
        if openPass {
            if inp.openKey == "opp" { opp.h += inp.openX }
            if inp.openKey == "me" { me.y -= inp.openX; me.h += inp.openX }
        }
        let dockH = css.btn + safe.b + 6
        let rw = (VW - safe.r) - rx
        let dock = TRect(x: rx, y: VH - dockH, w: rw, h: dockH)
        let hand = TRect(x: rx, y: dock.y - handH, w: rw, h: handH)
        var bar = TRect(x: lx, y: top.y + 3, w: paneW, h: 44)
        if bar.w > 460 { bar.x = lx + (bar.w - 460) / 2; bar.w = 460 }
        return VRects(top: top, bar: bar, opp: opp, mid: mid, me: me, hand: hand, dock: dock, pane: TRect(x: lx, y: 0, w: paneW, h: VH),
                      hw: hw, hb: hb, hpad: hpad, btn: css.btn)
    }

    func layoutHand(_ V: VRects) -> HandLayout {
        let n = inp.handN
        let hw = V.hw.rounded()
        let hh = (V.hw / inp.ratio).rounded()
        let cw = V.hand.w
        let hardL = inp.split || inp.safe.l > 0.5, hardR = inp.safe.r > 0.5
        let fan = n > 1 ? fanFor(n: n, hw: hw, hh: hh, cw: cw, pad: V.hb, hardL: hardL, hardR: hardR) : nil
        let step = fan?.step ?? (n < 2 ? hw : 44)
        let wide = hw + Double(n - 1) * step
        var left0 = (cw - wide) / 2
        if fan == nil && n > 1 { left0 = 10 }
        if let fan, n > 1, hardL || hardR {
            let lean = ceil(fan.lean) + 4
            let lo = hardL ? lean : lean - TableKit.fanOut * hw
            let hi = cw - wide - (hardR ? lean : lean - TableKit.fanOut * hw)
            left0 = lo <= hi ? max(lo, min(hi, (cw - wide) / 2)) : (lo + hi) / 2
        }
        let mid = Double(n - 1) / 2
        var cards: [HandCard] = []
        for k in 0..<max(n, 0) {
            let a = fan.map { (Double(k) - mid) * $0.th } ?? 0
            let y = fan.map { $0.R * (1 - cos(a * .pi / 180)) * $0.k } ?? 0
            cards.append(HandCard(left: left0 + Double(k) * step, top: V.hpad, w: hw, h: hh, r: a, y: y))
        }
        return HandLayout(cards: cards, step: step, fan: fan != nil, tight: n > 1 && step < 62)
    }

    /// 手牌里有没有哪张盖住屏幕上的点 (x, y)
    func handCovers(_ V: VRects, _ H: HandLayout, _ x: Double, _ y: Double) -> Bool {
        let hr = V.hand
        return H.cards.contains { c in
            let a = c.r * .pi / 180
            let dx = x - (hr.x + c.left + c.w / 2)
            let dy = y - (hr.y + c.top + c.h + c.y)
            let lx = dx * cos(a) + dy * sin(a)
            let ly = -dx * sin(a) + dy * cos(a)
            return abs(lx) <= c.w / 2 && ly <= 0 && ly >= -c.h
        }
    }

    struct Size { var w: Double, h: Double, stW: Double, stH: Double }

    func itemSize(_ it: ItemInput, tw: Double, zstep: Double = TableKit.zc) -> Size {
        let th = tw / inp.ratio
        if it.kind == .bank {
            let pileW = tw + Double(it.n - 1) * 4
            return Size(w: max(44, pileW, it.capW).rounded(), h: (18 + 4 + th).rounded(), stW: pileW.rounded(), stH: th.rounded())
        }
        let stH = th + Double(it.n - 1) * zstep
        return Size(w: tw.rounded(), h: (18 + 4 + stH).rounded(), stW: tw.rounded(), stH: stH.rounded())
    }

    struct Bleed { var l: Double, r: Double, vl: Double, vr: Double, hl: Bool, hr: Bool }

    struct Measure {
        var th: Double
        var gap: Double, gapMax: Double, wcap: Double
        var ws: [Double], hs: [Double], he: [Double]
        var sizes: [Size]
        var Ra: Double, Rb: Double, al: Double, ar: Double
        var hardL: Bool, hardR: Bool
        var half: [Double], outer: [Double]
        /// 每项挨着外弧那头的半径（拉开时每叠往外摊开，各不一样）
        var ra: [Double]
        var zs: Double
        func rel(_ gapA: Double) -> [Double] {
            var r = [0.0]
            for k in 1..<max(half.count, 1) { r.append(r[k - 1] + half[k - 1] + gapA + half[k]) }
            return Array(r.prefix(half.count))
        }
        func spanOf(_ r: [Double]) -> Double { r[r.count - 1] + outer[0] + outer[outer.count - 1] }
    }

    func zoneLayout(_ V: VRects, _ H: HandLayout, key: String) -> ZoneLayout {
        let inv = key == "opp"
        let R = inv ? V.opp : V.me
        let side = inv ? inp.opp : inp.me
        let W = R.w.rounded(), Hh = R.h.rounded()
        let ratio = inp.ratio
        let zx = openPass && inp.openKey == key ? inp.openX : 0
        let s = inp.safe
        let gr = V.pane
        let l0 = max(0, R.x - max(gr.x, s.l)), r0 = max(0, min(gr.maxX, inp.W - s.r) - R.maxX)
        var bl = Bleed(l: l0, r: r0, vl: max(0, R.x - gr.x), vr: max(0, gr.maxX - R.maxX), hl: s.l > 0.5 || gr.x > 2, hr: s.r > 0.5 || gr.maxX < inp.W - 2)
        if inv { bl = Bleed(l: bl.r, r: bl.l, vl: bl.vr, vr: bl.vl, hl: bl.hr, hr: bl.hl) }
        // 拉开：圆环按收起时的高度算，圆心和内弧不动、外弧往外推出去 zx
        var g = arcGeom(W, zx > 0 ? (R.h - zx).rounded() : Hh, ext: max(bl.vl, bl.vr) + 16, drop: inv ? 40 : .infinity)
        if zx > 0 { g.H = Hh; g.cy += zx; g.R1 += zx; g.Hb += zx }
        var U: ZonePocket? = nil
        if inv {
            let zt = R.y
            let br = V.bar
            let yb = Hh - (br.y + br.h + max(20, min(40, inp.H * 0.04)) - zt)
            let u = ZonePocket(yb: yb, yt: Hh - (br.y - zt), ybar: Hh - (br.y + br.h - zt), hw: max(64, br.w / 2 - 4), top0: Hh + zt - 4)
            if u.yt - u.yb > 8 { g.Hb = max(40, min(g.Hb, yb - 2)); U = u }
        }
        var petal: ZonePetal? = nil
        if inv, let u = U {
            if zx > 0 {
                // 拉开：扇形按收起时的兜算（同一个），只有外弧往外推出去
                let p0 = mkPetal(ZonePocket(yb: u.yb - zx, yt: u.yt - zx, ybar: u.ybar - zx, hw: u.hw, top0: u.top0 - zx), W: W, bl: bl, rt: ratio)
                petal = ZonePetal(cy: p0.cy + zx, rU: p0.rU, Ra: p0.Ra, Rout: p0.Rout + zx, Rin: p0.Rin, pitch: p0.pitch, th: p0.th, len: p0.len + zx)
            } else {
                petal = mkPetal(u, W: W, bl: bl, rt: ratio)
            }
        }
        var items = Array(side.items.enumerated())
        if inv { items.reverse() }
        let n = items.count
        let maxN = items.reduce(1) { m, e in e.element.kind == .set ? max(m, e.element.n) : m }
        let xl = -(W / 2 + bl.l), xr = W / 2 + bl.r

        func measure(_ th: Double, gap: Double, gapMax: Double) -> Measure? {
            guard n > 0 else { return nil }
            let tw = th * ratio
            // 拉开时每张错开得多：最高那叠摊开正好碰到推出去的外弧
            let zs = zx > 0 ? max(TableKit.zc, min(th * 0.22, TableKit.zc + (zx - 4) / max(1, Double(maxN - 1)))) : TableKit.zc
            let sizes = items.map { itemSize($0.element, tw: tw, zstep: zs) }
            let ws = sizes.map(\.w), hs = sizes.map(\.h)
            let hc = zx > 0 ? items.map { itemSize($0.element, tw: tw).h } : hs   // 收起时每项多高
            var Ra: Double, Rb: Double, al: Double, ar: Double
            if let petal {
                Rb = petal.Rin; Ra = petal.Ra
                ar = 2 * petal.pitch + (th * ratio) / 2 / Ra + 1e-3; al = -ar
            } else {
                Ra = g.R1 - zx - TableKit.arcTop
                Rb = max(Ra * 0.4, Ra - hc.max()!)
                al = asin(clamp(xl / Ra, -1, 1)) + 4 / Ra
                ar = asin(clamp(xr / Ra, -1, 1)) - 4 / Ra
            }
            return Measure(th: th, gap: gap, gapMax: gapMax, wcap: TableKit.fitWcap, ws: ws, hs: hs, he: hc, sizes: sizes,
                           Ra: Ra, Rb: Rb, al: al, ar: ar, hardL: bl.hl, hardR: bl.hr,
                           half: ws.map { $0 / 2 / Rb }, outer: ws.map { $0 / 2 / Ra },
                           ra: zip(hs, hc).map { Ra + $0 - $1 }, zs: zs)
        }

        func fit() -> Measure? {
            let per = 5.0
            let lim = petal?.len ?? (g.Hb - 2 * TableKit.arcTop)
            let keep = zx > 0 && zoneTh[key] != nil   // 拉开：牌和收起时一样大，只把每叠摊开
            var th = zoneTh[key] ?? (TableKit.fitWcap / ratio)
            guard var m = measure(th, gap: TableKit.fitGap, gapMax: TableKit.fitGapMax) else { return nil }
            if let petal {
                if !keep {
                    let capH = m.he.max()! - th - (TableKit.zmax - 1) * TableKit.zc
                    th = max(42, min(petal.th, petal.len - capH - (TableKit.zmax - 1) * TableKit.zc))
                }
                let gp = petal.pitch * petal.Rin - th * ratio
                m = measure(th, gap: gp, gapMax: gp)!
                if zx == 0 { zoneTh[key] = th }
                return m
            }
            if keep { return m }
            let bankIdx = items.firstIndex { $0.element.kind == .bank }
            func extra() -> Double { bankIdx.map { max(0, m.ws[$0] - th * ratio) } ?? 0 }
            for _ in 0..<16 {
                var t2 = min(TableKit.fitWcap / ratio, (th * lim) / max(1, m.he.max()!))
                let ends = Double((m.hardL ? 0 : 1) + (m.hardR ? 0 : 1))
                t2 = min(t2, ((m.ar - m.al) * m.Rb - (per - 1) * TableKit.fitGap - extra()) / (per - ends * TableKit.arcOut * m.Rb / m.Ra) / ratio)
                t2 = max(42, t2)
                if abs(t2 - th) < 0.5 { break }
                th = t2
                m = measure(th, gap: TableKit.fitGap, gapMax: TableKit.fitGapMax)!
            }
            zoneTh[key] = th
            if inv && petal == nil {
                let g3 = max(TableKit.fitGap, ((m.ar - m.al) * m.Rb - per * th * ratio - extra()) / (per - 1))
                m = measure(th, gap: g3, gapMax: g3)!
            }
            return m
        }

        let m = fit()
        if let m { g.R2 = max(g.R2, m.Ra - m.he.max()! - TableKit.arcTop) }
        var z = ZoneLayout(inv: inv, rect: R, W: W, H: Hh, g: g, petal: petal, pocket: U,
                           grip: TRect(x: g.cx - 20, y: -5 - 6, w: 40, h: 5), gripIdle: maxN < 2, ext: max(bl.vl, bl.vr) + 48)
        z.openX = zx
        z.maxN = maxN
        if let m { z.zstep = m.zs }
        z.arcPath = drawArc(g, ext: z.ext, U: U, petal: petal)
        z.cy = petal?.cy ?? g.cy

        // 手牌张数：花瓣时在顶栏和兜之间的正中；不然在内弧外面、靠屏幕右边，跟着弧转
        let zw = side.zcW, zh = side.zcH
        if let petal, let U {
            z.zcount = ZoneCount(left: g.cx - zw / 2, top: (U.yb + U.ybar) / 2 - zh / 2, rot: 0, w: zw, h: zh)
            if inp.stake > 1 {
                let Rc = petal.Rout + 5 + 12 + inp.stakeH / 2
                z.stakeAt = TPoint(g.cx - inp.stakeW / 2, petal.cy - Rc - inp.stakeH / 2)
                z.stakeR = Rc
            }
        } else {
            let Rc = g.R2 - 6 - zh / 2
            let x = xr - zw / 2 - 8
            let a = asin(clamp(x / Rc, -1, 1))
            let yc = g.cy - Rc * cos(a)
            var zc = ZoneCount(left: g.cx + Rc * sin(a) - zw / 2, top: yc - zh / 2, rot: a, w: zw, h: zh)
            if !inv {
                for _ in 0..<16 {
                    let ca = abs(cos(a)), sa = abs(sin(a))
                    let bw = zw * ca + zh * sa, bh = zw * sa + zh * ca
                    let cxs = R.x + zc.left + zw / 2, cys = R.y + zc.top + zh / 2
                    let L = cxs - bw / 2, Rt = cxs + bw / 2, T = cys - bh / 2, B = cys + bh / 2
                    let pts = [(L, B), ((L + Rt) / 2, B), (Rt, B), (L, T + bh / 2), (Rt, T + bh / 2)]
                    if !pts.contains(where: { handCovers(V, H, $0.0, $0.1 + 3) }) { break }
                    zc.top -= 4
                }
            } else {
                let lim = Hh - zh - (V.bar.maxY + 4 - R.y)
                if zc.top > lim { zc.top = lim }
            }
            z.zcount = zc
            if inv && inp.stake > 1 {
                let gh = 5.0 + 12
                z.stakeAt = TPoint(g.cx - inp.stakeW / 2, g.cy - g.R1 - gh - inp.stakeH)
                z.stakeR = g.R1 + gh + inp.stakeH / 2
            }
        }
        guard let m else { return z }

        // 沿圆环排开：放得下就匀开、以中线为中心；略放不下两头伸出屏幕一点；再不行滑着看
        let ws = m.ws, Ra = m.Ra, Rb = m.Rb, al = m.al, ar = m.ar, outer = m.outer
        var rel = m.rel(m.gap / Rb)
        let span = m.spanOf(rel)
        func arcMid(_ r: [Double]) -> Double { (outer[0] - r[n - 1] - outer[n - 1]) / 2 }
        var a0 = 0.0
        var range: (lo: Double, hi: Double)? = nil
        if n < 2 || span <= ar - al {
            let extra = n > 1 ? min((m.gapMax - m.gap) / Rb, (ar - al - span) / Double(n - 1)) : 0
            rel = m.rel(m.gap / Rb + extra)
            a0 = max(al + outer[0], min(ar - outer[n - 1] - rel[n - 1], arcMid(rel)))
        } else if span <= ar - al + TableKit.arcOut * ((m.hardL ? 0 : ws[0]) + (m.hardR ? 0 : ws[n - 1])) / Ra {
            a0 = arcMid(rel)
            if m.hardL { a0 = max(a0, al + outer[0]) }
        } else {
            let rg = (lo: ar - outer[n - 1] - rel[n - 1], hi: al + outer[0])
            range = rg
            func nearest(_ a: Double) -> Double {
                var best = a, bd = Double.infinity
                for r in rel {
                    let v = clamp(-r, rg.lo, rg.hi)
                    if abs(v - a) < bd { bd = abs(v - a); best = v }
                }
                return best
            }
            let user = inv ? inp.scrollOpp : inp.scrollMe
            var start = user ?? arcScroll[key] ?? nearest(arcMid(rel))
            if user == nil, let f = inv ? inp.freshOpp : inp.freshMe, let k = items.firstIndex(where: { $0.offset == f }) {
                let at = start + rel[k]
                if at - outer[k] < al || at + outer[k] > ar { start = -rel[k] }
            }
            if user == nil, let f = inv ? inp.focusOpp : inp.focusMe, let k = items.firstIndex(where: { $0.offset == f }) { start = -rel[k] }
            arcScroll[key] = clamp(start, rg.lo, rg.hi)
            a0 = arcScroll[key]!
            if let petal {
                let T = 4 * Hh + 2000
                func ray(_ a: Double) -> TPoint { TPoint(g.cx + T * sin(a), petal.cy - T * cos(a)) }
                let ca = 2.5 * petal.pitch
                z.clip = [TPoint(g.cx, petal.cy), ray(-ca), TPoint(g.cx - T, petal.cy - T), TPoint(g.cx + T, petal.cy - T), ray(ca)]
            }
        }
        // 说明收短：比和左右邻居的间距宽（留 6）就换短的
        let tight: [Bool] = items.enumerated().map { k, it in
            if n < 2 { return false }
            let pitch = min(k > 0 ? rel[k] - rel[k - 1] : .infinity, k < n - 1 ? rel[k + 1] - rel[k] : .infinity) * (Ra - 9)
            return it.element.capW > pitch - 6
        }
        // 投影（warpRow）+ 摆放（placeRow）
        let rIn = petal?.Rin ?? (Ra - m.he.max()!)
        let cy = petal?.cy ?? g.cy
        for (k, it) in items.enumerated() {
            let sz = m.sizes[k]
            var pt = min(k > 0 ? rel[k] - rel[k - 1] : .infinity, k < n - 1 ? rel[k + 1] - rel[k] : .infinity)
            if !pt.isFinite { pt = (sz.stW + 12) / rIn }
            let w = sz.w
            let Rk = m.ra[k]
            let rI = max(rIn, Rk - sz.h)
            let a = max(0.02, pt / 2 - 3 / rI)
            let stTop = 22.0, stLeft = (w - sz.stW) / 2
            let r0 = Rk - stTop
            let rm = (r0 + rI) / 2
            func half(_ r: Double) -> Double { sz.stW / 2 + (r - rm) * sin(a) * TableKit.warp }
            func at(_ r: Double, _ sgn: Double) -> TPoint { TPoint(w / 2 + sgn * half(r) - stLeft, Rk - r * cos(a) - stTop) }
            let q = inv ? [at(rI, 1), at(rI, -1), at(r0, -1), at(r0, 1)] : [at(r0, -1), at(r0, 1), at(rI, 1), at(rI, -1)]
            let ang = a0 + rel[k]
            let yt = cy - Rk * cos(ang)
            let x = g.cx + Rk * sin(ang) - ws[k] / 2
            z.items.append(PlacedItem(kind: it.element.kind, index: it.offset, x: x, y: yt, ar: ang, w: w, h: sz.h,
                                      stW: sz.stW, stH: sz.stH, quad: q, tight: tight[k]))
        }
        z.tw = m.th * ratio
        z.th = m.th
        z.range = range
        z.a0 = a0
        z.rel = rel
        z.Ra = Ra
        return z
    }

    /// 对方那块收起时的「花瓣」：围着顶栏下那个兜的圆心扇形排开，挑牌能最宽的那个半径
    func mkPetal(_ U: ZonePocket, W: Double, bl: Bleed, rt: Double) -> ZonePetal {
        let sg = U.yt - U.yb
        let rU = (U.hw * U.hw + sg * sg) / (2 * sg)
        let L = U.yb - 2 - 2 * TableKit.arcTop
        let capH = 24.0
        let zs = (TableKit.zmax - 1) * TableKit.zc
        var best: (Ra: Double, pitch: Double, th: Double)? = nil
        func uY(_ x: Double) -> Double {
            let ax = abs(x)
            if ax >= U.hw + 8 { return U.top0 }
            return min(U.ybar - 2, ax < U.hw ? U.yb + rU - sqrt(rU * rU - ax * ax) : .infinity)
        }
        var Ra = rU + L
        while Ra <= 4 * W {
            let cy = 2 + TableKit.arcTop + Ra
            var th = L - capH - zs
            var pitch = 0.0
            for _ in 0..<10 {
                pitch = asin(min(1, (W / 2 + min(bl.l, bl.r) + (bl.hl || bl.hr ? 0 : TableKit.arcOut) * th * rt) / Ra)) / 2.5
                let sa = sin(pitch / 2)
                let hs = th + zs
                let rI = Ra - capH - hs
                th = min(L - capH - zs, (2 * (rI * sa - 1.5 + (hs / 2) * sa * TableKit.warp)) / rt)
            }
            var k = 0
            while k < 30 && th > 42 {
                let rI = Ra - capH - th - zs
                let ok = [1.5, 2.0].allSatisfy { kp in
                    [-1.0, 1.0].allSatisfy { sg2 in
                        let t = kp * pitch + sg2 * (th * rt) / 2 / rI
                        return cy - rI * cos(t) <= uY(rI * sin(t)) - TableKit.arcTop
                    }
                }
                if ok { break }
                th *= 0.97
                k += 1
            }
            if best == nil || th > best!.th { best = (Ra, pitch, th) }
            Ra *= 1.06
        }
        let b = best ?? (rU + L, 0.1, 42)
        return ZonePetal(cy: 2 + TableKit.arcTop + b.Ra, rU: rU, Ra: b.Ra, Rout: b.Ra + TableKit.arcTop, Rin: b.Ra - L, pitch: b.pitch, th: b.th, len: L)
    }

    /// 网页端 drawArc：两条弧都画到块外面 ext 处再竖着收口；对方那块的上沿是顶栏下的兜
    func drawArc(_ g: ArcGeom, ext: Double, U: ZonePocket?, petal: ZonePetal?) -> [PathCmd] {
        let X = min(g.W / 2 + ext, g.R2 * 0.98)
        func y(_ R: Double) -> Double { g.cy - sqrt(R * R - X * X) }
        if let U, let petal {
            let A = asin(min(1, (g.W / 2 + ext) / petal.Rout))
            func Q(_ a: Double) -> (Double, Double) { (g.cx + petal.Rout * sin(a), petal.cy - petal.Rout * cos(a)) }
            let far = g.H + 120
            let sg = U.yt - U.yb
            let r = (U.hw * U.hw + sg * sg) / (2 * sg)
            let ex = g.cx + petal.Rout * sin(A)
            let q0 = Q(-A), q1 = Q(A)
            return [.move(q0.0, q0.1), .arc(r: petal.Rout, large: false, sweep: true, x: q1.0, y: q1.1),
                    .line(ex, far), .line(g.cx + U.hw, far), .line(g.cx + U.hw, U.yt),
                    .arc(r: r, large: sg > U.hw, sweep: false, x: g.cx - U.hw, y: U.yt),
                    .line(g.cx - U.hw, far), .line(2 * g.cx - ex, far), .close]
        }
        if let U {
            let sg = U.yt - U.yb
            let r = (U.hw * U.hw + sg * sg) / (2 * sg)
            let far = g.H + 120
            return [.move(g.cx - X, y(g.R1)), .arc(r: g.R1, large: false, sweep: true, x: g.cx + X, y: y(g.R1)),
                    .line(g.cx + X, far), .line(g.cx + U.hw, far), .line(g.cx + U.hw, U.yt),
                    .arc(r: r, large: sg > U.hw, sweep: false, x: g.cx - U.hw, y: U.yt),
                    .line(g.cx - U.hw, far), .line(g.cx - X, far), .close]
        }
        return [.move(g.cx - X, y(g.R1)), .arc(r: g.R1, large: false, sweep: true, x: g.cx + X, y: y(g.R1)),
                .line(g.cx + X, y(g.R2)), .arc(r: g.R2, large: false, sweep: false, x: g.cx - X, y: y(g.R2)), .close]
    }

    /// 出牌区的圆环：外弧和自己地产区的内弧同一个圆心（中间留 10），内弧按出牌区自己的高度（块里坐标）
    func drawHandArc(_ V: VRects, me: ZoneLayout) -> [PathCmd] {
        let W = V.hand.w.rounded(), H = V.hand.h.rounded()
        let g = arcGeom(W, H)
        let mg = me.g
        var ox = mg.cx + V.me.x - V.hand.x, oy = mg.cy + V.me.y - V.hand.y, Ro = mg.R2 - 10
        if inp.split { ox = g.cx; oy = g.cy; Ro = g.R1 }
        let E = 48.0
        func y(_ cx: Double, _ cy: Double, _ R: Double, _ x: Double) -> Double { cy - sqrt(max(0, R * R - (x - cx) * (x - cx))) }
        let xl = -E - inp.safe.l, xr = W + E + inp.safe.r
        return [.move(xl, y(ox, oy, Ro, xl)), .arc(r: Ro, large: false, sweep: true, x: xr, y: y(ox, oy, Ro, xr)),
                .line(xr, y(g.cx, g.cy, g.R2, xr)), .arc(r: g.R2, large: false, sweep: false, x: xl, y: y(g.cx, g.cy, g.R2, xl)), .close]
    }

    /// 中间一排：回合台在两条外弧最近的地方，两边放颜色格（网页端 layoutMid）
    func layoutMid(_ V: VRects, opp: ZoneLayout, me: ZoneLayout) -> MidLayout {
        let mr = V.mid
        let W = mr.w
        let cx = W / 2
        var tg = opp.g
        if let p = opp.petal { tg.cy = p.cy; tg.R1 = p.Rout }
        let oa = (x: V.opp.x + V.opp.w - tg.cx - mr.x, y: V.opp.y + V.opp.h - tg.cy - mr.y, R: tg.R1)
        let ma = (x: V.me.x + me.g.cx - mr.x, y: V.me.y + me.g.cy - mr.y, R: me.g.R1)
        func yO(_ x: Double) -> Double { oa.y + sqrt(max(0, oa.R * oa.R - (x - oa.x) * (x - oa.x))) }
        func yM(_ x: Double) -> Double { ma.y - sqrt(max(0, ma.R * ma.R - (x - ma.x) * (x - ma.x))) }
        let gOBottom = V.opp.y + V.opp.h + 6 + 5
        let gMTop = V.me.y - 11
        let zbH = inp.stake > 1 ? inp.stakeH : 0
        let top0 = max(yO(cx), gOBottom - mr.y + 4)
        var top = top0 + (zbH > 0 ? zbH + 10 : 0)
        let bot = min(yM(cx), gMTop - mr.y - 4)
        let DMIN = 60.0
        var grew = false
        if midFloorN < 3 {
            midFloorN += 1
            let cur = mfl
            let room = max(0, V.opp.h - css.minOpp) + max(0, V.me.h - css.minMe)
            let v = max(0, min(80, cur + room, cur + DMIN - (bot - top - 4))).rounded()
            if abs(v - cur) >= 2 { mfl = v; grew = true } else { midFloorN = 3 }
        }
        let cramp = zbH > 0 && !grew && bot - top - 4 < 44
        if cramp { top = top0 }
        let D = max(44, min(100, W * 0.24, bot - top - 4)).rounded()
        let yc = (top + bot) / 2
        let xl = V.pane.x - mr.x + 6, xr = V.pane.maxX - mr.x - 6
        func side(_ s: Double) -> MidSide {
            let bw = 126.0, bh = 12.0
            let inner = cx + s * (D / 2 + 12)
            let sc = min(1, abs((s < 0 ? xl : xr) - inner) / bw)
            let outer = inner + s * bw * sc
            return MidSide(left: s < 0 ? outer : outer - bw * sc, top: yc - (bh * sc) / 2, scale: sc, w: bw, h: bh)
        }
        return MidLayout(stageLeft: cx - D / 2, stageTop: (top + bot) / 2 - D / 2, D: D, sideOpp: side(-1), sideMe: side(1),
                         top: top, bot: bot, grew: grew, cramp: cramp)
    }

    /// 对方地产区整体往上挪（上沿藏到顶栏下面），挪到对方的张数离顶栏还剩 8 为止，最多 64
    func oppLift(_ out: TableLayout) -> Bool {
        if oppLiftDone { return false }
        oppLiftDone = true
        guard let zc = out.opp.zcount else { return false }
        let R = out.V.opp
        let scrTop = R.y + R.h - zc.top - zc.h
        if !(scrTop < R.y + R.h / 2) { return false }
        let cur = oup
        let v = max(0, min(64, cur + scrTop - out.V.bar.maxY - 8)).rounded()
        if abs(v - cur) < 2 { return false }
        oup = v
        arcScroll = [:]
        return true
    }

    /// 花瓣放好以后，对方那块多出来的高度让给中间一排（--zcut）
    func oppFit(_ out: TableLayout) -> Bool {
        guard let pt = out.opp.petal, oppFitN < 3 else { return false }
        oppFitN += 1
        let cur = zcut
        var v = cur + pt.len - (pt.th + (TableKit.zmax - 1) * TableKit.zc + 24) - 6
        v = min(v, cur + max(0, out.V.opp.h - css.minOpp))
        v = max(0, min(140, v)).rounded()
        if abs(v - cur) < 3 { oppFitN = 3; return false }
        zcut = v
        arcScroll = [:]
        return true
    }
}

// MARK: - 透视

/// 网页端 quadMatrix：把 w × h 的方框投影到四个角 q（左上、右上、右下、左下），变换原点在左上角。
/// 返回 3×3 投影矩阵（行向量约定：[x y 1] · M），m13 / m23 是透视分量
public struct Projective: Equatable, Sendable {
    public var m11: Double, m12: Double, m13: Double
    public var m21: Double, m22: Double, m23: Double
    public var m31: Double, m32: Double, m33: Double

    public static func quad(w: Double, h: Double, _ q: [TPoint]) -> Projective {
        let x0 = q[0].x, y0 = q[0].y, x1 = q[1].x, y1 = q[1].y, x2 = q[2].x, y2 = q[2].y, x3 = q[3].x, y3 = q[3].y
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        var g = 0.0, k = 0.0
        if abs(dx3) > 1e-9 || abs(dy3) > 1e-9 {
            let det = dx1 * dy2 - dx2 * dy1
            g = (dx3 * dy2 - dx2 * dy3) / det
            k = (dx1 * dy3 - dx3 * dy1) / det
        }
        let a = x1 - x0 + g * x1
        let b = x3 - x0 + k * x3
        let d = y1 - y0 + g * y1
        let e = y3 - y0 + k * y3
        return Projective(m11: a / w, m12: d / w, m13: g / w, m21: b / h, m22: e / h, m23: k / h, m31: x0, m32: y0, m33: 1)
    }

    public func apply(_ x: Double, _ y: Double) -> TPoint {
        let X = x * m11 + y * m21 + m31
        let Y = x * m12 + y * m22 + m32
        let Wt = x * m13 + y * m23 + m33
        return TPoint(X / Wt, Y / Wt)
    }
}
