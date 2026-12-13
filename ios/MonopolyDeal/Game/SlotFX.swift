import SwiftUI

// 赌一把的老虎机（网页端 slotFx / gambleFx）：机器弹出来、拉杆一沉，三个转轮依次停下；赢了三个一样、金线亮起，
// 没中时多半先「吊悬念」（前两个一样，第三个慢慢爬过去）再「差一点！」。转轮的走法、格子、时间和网页端一样

struct SlotInfo: Equatable, Identifiable {
    let id = UUID()
    let title: String
    let result: String
    let won: Bool
    let plan: SlotPlan
    /// 停下以后（自己赌的）放什么声音
    let mine: Bool
    let big: Bool
    let jackpot: Bool
}

struct SlotPlan: Equatable {
    var line: [String]
    var antic: Bool
    var near: String?
    /// 三个转轮上的格子（定一次，界面重画也不变）
    var cells: [[String]] = []

    static let syms = ["sym7", "sym8", "diamond", "moneybag", "redpacket", "fireworks", "bow", "bell", "symQ", "symK"]
    static let low = ["sym8", "moneybag", "redpacket", "fireworks", "bow", "bell", "symQ", "symK"]
    static let intro = 0.22
    static let stop = [0.8, 1.1, 1.4]
    static let stay = [0.65, 0.9]

    /// 网页端 gamblePlan：赢了三个一样（头奖是钻石、×4 以上是 7）；没中 62% 吊悬念（前两个一样）
    static func gamble(won: Bool, mult: Int, jackpot: Bool) -> SlotPlan {
        var p: SlotPlan
        if won {
            let t = jackpot ? "diamond" : mult >= 4 ? "sym7" : low.randomElement()!
            p = SlotPlan(line: [t, t, t], antic: true, near: nil)
        } else if Double.random(in: 0..<1) < 0.62 {
            let t = ["sym7", "sym7", "diamond", "sym8"].randomElement()!
            p = SlotPlan(line: [t, t, syms.filter { $0 != t }.randomElement()!], antic: true, near: t)
        } else {
            let x = syms.randomElement()!
            p = SlotPlan(line: [x, syms.filter { $0 != x }.randomElement()!, syms.randomElement()!], antic: false, near: nil)
        }
        let plan = p
        p.cells = (0..<3).map { r in ReelPath.cells(ReelPath(r, antic: plan.antic).D, r, plan) }
        return p
    }

    /// 从开转到第三个停下（秒）
    var stopAt: Double { Self.intro + (antic ? Self.stop[1] + 1.3 : Self.stop[2]) }
}

/// 一个转轮的走法（单位：格）：先往回顿一下再加速，匀速转，减速停下带一点回弹；吊悬念的第三个先降到慢速慢慢爬
struct ReelPath {
    let D: Int
    let T: Double
    private let segs: [(Double, Double, Double)]
    private let k: Double
    private let vEnd: Double

    init(_ r: Int, antic: Bool) {
        let spd = 24.0
        var s: [(Double, Double, Double)] = [(0.12, -3, spd)]
        if r == 2 && antic {
            let c = SlotPlan.stop[1] + 0.05
            s += [(c - 0.12, spd, spd), (0.35, spd, 7), (0.4, 7, 7), (0.5, 7, 2.5)]
        } else {
            s += [(SlotPlan.stop[r] - 0.12 - 0.42, spd, spd), (0.42, spd, 4)]
        }
        var raw = 0.0
        for (d, a, b) in s { raw += (a + b) / 2 * d }
        D = Int(raw.rounded(.up))
        k = Double(D) / raw
        T = s.reduce(0) { $0 + $1.0 }
        vEnd = s[s.count - 1].2 * k
        segs = s
    }

    func at(_ t0: Double) -> Double {
        var t = t0
        if t >= T {
            let u = t - T
            let w = Double.pi / 0.16
            return u >= 0.32 ? Double(D) : Double(D) + (vEnd / w) * sin(w * u) * exp(-6 * u)
        }
        var p = 0.0
        for (d, a, b) in segs {
            if t <= d { return (p + a * t + (b - a) * t * t / (2 * d)) * k }
            p += (a + b) / 2 * d
            t -= d
        }
        return Double(D)
    }

    /// 转轮上的格子：第 1 格停在中线；差一点时第 0 格就是前两个转出来的图案；吊悬念时第 4 格先从中线晃过去
    static func cells(_ D: Int, _ r: Int, _ p: SlotPlan) -> [String] {
        var c = [String?](repeating: nil, count: D + 3)
        c[1] = p.line[r]
        if r == 2, let n = p.near { c[0] = n }
        if r == 2, p.antic, c.count > 6 { c[4] = p.near ?? p.line[0] }
        for j in c.indices where c[j] == nil {
            var k: String
            repeat { k = SlotPlan.syms.randomElement()! } while (j > 0 && k == c[j - 1]) || (j + 1 < c.count && k == c[j + 1])
            c[j] = k
        }
        return c.map { $0 ?? "sym7" }
    }
}

struct SlotView: View {
    let info: SlotInfo
    let size: CGSize
    let safe: EdgeInsets
    let done: () -> Void

    @State private var start = Date.distantFuture
    @State private var shown = false
    @State private var landed = false
    @State private var gone = false
    @State private var seen = [0, 0, 0]
    @State private var stopped = [false, false, false]
    @State private var teased = false
    private let paths: [ReelPath]
    private var cells: [[String]] { info.plan.cells }

    init(info: SlotInfo, size: CGSize, safe: EdgeInsets, done: @escaping () -> Void) {
        self.info = info
        self.size = size
        self.safe = safe
        self.done = done
        paths = (0..<3).map { ReelPath($0, antic: info.plan.antic) }
    }

    var body: some View {
        let sw = min(330, size.width - safe.leading - safe.trailing - 48, size.height * 0.58)
        TimelineView(.animation(paused: landed && gone)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            machine(sw: sw, t: t)
                .onChange(of: Int(max(0, t) * 60)) { _, _ in tick(t) }
        }
        .frame(width: sw)
        .position(x: safe.leading + (size.width - safe.leading - safe.trailing) / 2, y: size.height / 2 - size.height * 0.04 + 20)
        .scaleEffect(shown ? 1 : 0.86)
        .opacity(gone ? 0 : shown ? 1 : 0)
        .offset(y: gone ? -8 : 0)
        .allowsHitTesting(false)
        .onAppear {
            start = Date().addingTimeInterval(SlotPlan.intro)
            withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { shown = true }
            SoundFX.shared.play("lever", delay: SlotPlan.intro - 0.06)
        }
        .accessibilityElement()
        .accessibilityLabel("\(info.title)：\(info.result)")
    }

    private func machine(sw: CGFloat, t: Double) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                ArtImage(name: "slot", size: sw)
                    .shadow(color: Theme.ink.opacity(0.38), radius: 18, y: 20)
                    .saturation(landed && !info.won ? 0.75 : 1)
                    .brightness(landed && !info.won ? -0.08 : 0)
                Text(landed && !info.won && info.plan.near != nil ? "差一点！" : info.title)
                    .font(.system(size: sw * 0.056, weight: .heavy))
                    .tracking(sw * 0.056 * 0.02)
                    .foregroundStyle(.white)
                    .shadow(color: Theme.ink.opacity(0.7), radius: 0, y: 2)
                    .shadow(color: landed && info.plan.near != nil ? Theme.goldHi.opacity(0.95) : .clear, radius: 7)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
                    .frame(width: sw * 0.52, height: sw * 0.13)
                    .offset(x: sw * 0.24, y: sw * 0.125)
                ForEach(0..<3, id: \.self) { r in reel(r, sw: sw, t: t) }
                // 中线：赢了金色发光
                Capsule()
                    .fill(info.won ? Theme.goldHi : Theme.wineHi.opacity(0.55))
                    .frame(width: sw * (1 - 0.145 - 0.16), height: 2)
                    .shadow(color: Theme.gold.opacity(0.85), radius: 6)
                    .offset(x: sw * 0.145, y: sw * 0.513 - 1)
                    .opacity(landed && info.won ? 1 : 0)
            }
            .frame(width: sw, height: sw, alignment: .topLeading)
            Text(info.result)
                .font(.system(size: info.won ? 16 : 14, weight: .bold))
                .foregroundStyle(info.won ? Theme.ink : .white)
                .lineLimit(1)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Capsule().fill(info.won ? AnyShapeStyle(Theme.goldFace) : AnyShapeStyle(Theme.wineGrad)))
                .overlay(Capsule().stroke(info.won ? Color(hex: 0xf4e6c0) : Theme.goldHi, lineWidth: 2))
                .shadow(color: info.won ? Theme.gold.opacity(0.7) : .clear, radius: 14)
                .opacity(landed ? 1 : 0)
                .scaleEffect(landed ? 1 : 0.9)
                .animation(.easeOut(duration: 0.26), value: landed)
        }
    }

    private func reel(_ r: Int, sw: CGFloat, t: Double) -> some View {
        let lefts = [0.166, 0.388, 0.616], widths = [0.198, 0.202, 0.199]
        let w = sw * widths[r], h = sw * 0.314
        let c = w
        let q = paths[r]
        let pos = landed ? Double(q.D) : (t <= 0 ? 0 : q.at(t))
        let y = h / 2 - (Double(q.D) + 1.5 - pos) * c
        let blur = !landed && t > 0 && t < (r == 2 && info.plan.antic ? SlotPlan.stop[1] + 0.3 : q.T - 0.18)
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(Array(cells[r].enumerated()), id: \.offset) { k, s in
                    ArtImage(name: s, size: c * 0.9)
                        .frame(width: c, height: c)
                        .scaleEffect(landed && info.won && k == 1 ? 1.12 : 1)
                }
            }
            .offset(y: y)
            .blur(radius: blur ? 1.3 : 0)
            LinearGradient(stops: [.init(color: Theme.ink.opacity(0.34), location: 0), .init(color: Theme.ink.opacity(0), location: 0.3),
                                   .init(color: Theme.ink.opacity(0), location: 0.7), .init(color: Theme.ink.opacity(0.34), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            if r == 2 && teased && !landed {
                Rectangle().strokeBorder(Theme.goldHi, lineWidth: sw * 0.01)
                    .shadow(color: Theme.gold.opacity(0.75), radius: sw * 0.03)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipped()
        .offset(x: sw * lefts[r], y: sw * 0.356)
    }

    /// 每一帧：转过一格响一下，停下「咚」一声；第二个停下后吊悬念；第三个停下就揭晓
    private func tick(_ t: Double) {
        guard !landed, t > 0 else { return }
        for r in 0..<3 {
            let pos = Int(paths[r].at(t))
            if pos > seen[r] { seen[r] = pos; if r == 0 { SoundFX.shared.play("reel") } }
            if !stopped[r] && t >= paths[r].T {
                stopped[r] = true
                SoundFX.shared.play("reelStop")
                Haptics.tap()
                if r == 2 { land() }
            }
        }
        if info.plan.antic && !teased && t >= SlotPlan.stop[1] {
            teased = true
            SoundFX.shared.play("tease")
        }
        if t > info.plan.stopAt + 0.6 { land() }
    }

    private func land() {
        guard !landed else { return }
        landed = true
        let sfx = SoundFX.shared
        if info.mine && info.won {
            sfx.play(info.big ? "jackpot" : "double")
            sfx.play("chips", delay: 0.12)
            if info.jackpot { sfx.play("jackpot", delay: 0.6) }
            Haptics.success()
        } else if info.mine {
            sfx.play("bust")
            Haptics.warning()
        } else if info.won {
            sfx.play("chips")
        } else {
            sfx.play("pop")
        }
        Task {
            try? await Task.sleep(for: .seconds(SlotPlan.stay[info.won ? 1 : 0]))
            withAnimation(.easeOut(duration: 0.24)) { gone = true }
            try? await Task.sleep(for: .seconds(0.3))
            done()
        }
    }
}
