import SwiftUI
import Observation

/// 牌桌上只属于界面的状态：点开的那张手牌、打开的面板
@MainActor
@Observable
final class TableState {
    enum Sheet: Equatable {
        /// 点了一张手牌：看牌 + 怎么打（网页端选中手牌弹出的面板）
        case card(Int)
        /// 打出一张牌之前要选的东西（颜色、租金翻倍、赌一把、目标……）
        case play(Int)
        /// 看某人的银行
        case bank(Int)
        /// 调整自己桌上的一张地产（多功能地产换颜色）
        case move(Int)
        /// 顶部信息条拉下来：设置、表情、聊天、弃牌堆、认输
        case drawer
        /// 结束页
        case result
    }

    var sheet: Sheet?
    /// 回应 / 弃牌面板被手动收起（网页端点主按钮再打开）
    var answerHidden = false

    func open(_ s: Sheet) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { sheet = s }
        Haptics.tap()
    }

    func close() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { sheet = nil }
    }
}

/// 对局页（网页端 gameHTML）：从上到下——顶部信息条 → 对方地产区（弧形，和自己这块互为镜像）→ 中间一排（两边颜色格、
/// 中央回合指示器）→ 自己的地产区 → 扇形手牌 → 主按钮。展开的 Duo / iPad 分两栏：左栏牌桌，右栏手牌和主按钮（不放对局记录）
struct GameScreen: View {
    let session: GameSession
    @State private var table = TableState()

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 600 && g.size.width > g.size.height * 0.9
            ZStack {
                Theme.paper.ignoresSafeArea()
                if wide {
                    HStack(spacing: 0) {
                        TableColumn(session: session, table: table, size: CGSize(width: g.size.width / 2, height: g.size.height), screen: g.size)
                            .frame(width: g.size.width / 2)
                        VStack(spacing: 0) {
                            Spacer(minLength: 8)
                            CardPreview(session: session, table: table)
                            HandFan(session: session, table: table, width: g.size.width / 2 - 24, cardWidth: min(96, g.size.width * 0.09))
                            Dock(session: session, table: table)
                        }
                        .padding(.horizontal, 12)
                        .frame(width: g.size.width / 2)
                    }
                } else {
                    let hw = TableSizes.handCard(g.size)
                    let handH = hw / Theme.cardRatio + 26 + 8 + hw * 0.26
                    let tableH = max(300, g.size.height - handH - 66)
                    VStack(spacing: 0) {
                        TableColumn(session: session, table: table, size: CGSize(width: g.size.width, height: tableH), screen: g.size)
                            .frame(height: tableH)
                        HandFan(session: session, table: table, width: g.size.width, cardWidth: hw)
                        Dock(session: session, table: table)
                    }
                }
            }
        }
        .overlay { GameSheets(session: session, table: table) }
        .onChange(of: session.options?.respond?.pendingId) { _, new in
            if new != nil { table.answerHidden = false; if table.sheet != .drawer { table.sheet = nil } }
        }
        .onChange(of: session.options?.discard?.count) { _, new in
            if new != nil { table.answerHidden = false }
        }
        .onChange(of: session.view?.isOver ?? false) { _, over in
            if over { table.open(.result) }
        }
        .onAppear {
            // 进来时已经结束了（重连、演示）：直接看结果
            if session.view?.isOver == true { table.sheet = .result }
        }
        .onChange(of: session.view?.players[safe: session.me]?.hand ?? []) { _, ids in
            // 点开的那张已经不在手里（打出去了、被弃了）：收起面板
            if case .card(let id) = table.sheet, !ids.contains(id) { table.close() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: session.batch?.serial)
    }
}

/// 牌桌那一列：信息条、对方地产区、中间一排、自己的地产区
struct TableColumn: View {
    let session: GameSession
    let table: TableState
    /// 牌桌这一列能用的大小（手机上是扣掉手牌和主按钮以后的）
    let size: CGSize
    /// 整个窗口（网页端的 vw / svh 按它算）
    let screen: CGSize

    var body: some View {
        let mh = TableSizes.midHeight(screen)
        let zoneH = max(110, (size.height - mh) / 2)
        let s = ArcMath.sagitta(size.width, zoneH)
        // 牌的大小：网页端的桌面卡宽，再按两块的高度收——对方那块要让出顶栏下面那个兜，自己那块要让出弧的弯度
        var pocket = 50 + min(40, max(20, zoneH * 0.12))
        var th = min(zoneH - 41 - pocket - 10, zoneH - 41 - s - 14, TableSizes.tableCard(screen) / Theme.cardRatio)
        if th < 60 {
            // 矮屏（Duo 合上的外屏横着）：兜放浅，紧贴顶栏
            pocket = 54
            th = min(zoneH - 41 - pocket - 10, zoneH - 41 - s - 14, TableSizes.tableCard(screen) / Theme.cardRatio)
        }
        let tw = max(30, th * Theme.cardRatio)
        return VStack(spacing: 0) {
            OppZone(session: session, table: table, cardWidth: tw, pocket: pocket)
                .frame(height: zoneH)
            MidRow(session: session, table: table, height: mh)
            MyZone(session: session, table: table, cardWidth: tw)
                .frame(height: zoneH)
        }
        .overlay(alignment: .top) {
            TopBar(session: session, table: table)
                .padding(.horizontal, 10)
                .padding(.top, 6)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// 尺寸（网页端的 CSS 变量）
enum TableSizes {
    /// 桌面卡宽：clamp(46px, min(13.4vw, 8.8svh), 76px)
    static func tableCard(_ s: CGSize) -> CGFloat { min(76, max(46, min(s.width * 0.134, s.height * 0.088))) }
    /// 手牌卡宽：clamp(56px, min(20.5vw, 10.5svh), 100px)
    static func handCard(_ s: CGSize) -> CGFloat { min(100, max(56, min(s.width * 0.205, s.height * 0.105))) }
    /// 中间一排的高：clamp(60px, 9svh, 88px)
    static func midHeight(_ s: CGSize) -> CGFloat { min(88, max(60, s.height * 0.09)) }
}

// MARK: - 顶部信息条

/// 一整条胶囊：平时说这一刻的状态（轮到谁、要做什么、连接情况），有提示时换成提示；点开是下拉面板（设置、表情、聊天）
struct TopBar: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        let n = session.notice
        let tone: StageText.Tone = n.map { $0.kind == .error ? .err : .note } ?? StageText.tone(session)
        let text = n?.text ?? StageText.line(session)
        Button {
            if session.view?.isOver == true { table.open(.result) } else { table.open(.drawer) }
        } label: {
            ZStack(alignment: .bottom) {
                Text(text)
                    .font(.ui(14, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentTransition(.opacity)
                Capsule().fill(fg(tone).opacity(0.18)).frame(width: 26, height: 3).padding(.bottom, 4)
            }
            .foregroundStyle(fg(tone))
            .frame(height: 44)
            .frame(maxWidth: 460)
            .background {
                switch tone {
                case .err: Capsule().fill(Theme.wineGrad)
                case .note: Capsule().fill(Theme.ink)
                default: Capsule().fill(.ultraThinMaterial).overlay(Capsule().fill(Color.white.opacity(0.75)))
                }
            }
            .clipShape(Capsule())
            .shadow(color: Theme.ink.opacity(0.1), radius: 7, y: 4)
            .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.05), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: text)
        .task(id: n?.id) {
            guard let n else { return }
            try? await Task.sleep(for: .seconds(n.kind == .error ? 3 : 2.4))
            if session.notice?.id == n.id { session.notice = nil }
        }
        .accessibilityHint(session.view?.isOver == true ? "点开看结果" : "点开：更多、表情和消息")
    }

    private func fg(_ t: StageText.Tone) -> Color {
        switch t {
        case .err: return .white
        case .note: return Theme.goldHi
        case .warn: return Theme.wineHi
        case .base: return Theme.ink
        }
    }
}

/// 回合台那一行的说法（网页端 stageInfo / stageLine）
@MainActor
enum StageText {
    enum Tone { case base, warn, note, err }

    static func tone(_ s: GameSession) -> Tone {
        s.net == .open || s.demo ? .base : .warn
    }

    static func line(_ s: GameSession) -> String {
        if !s.demo {
            switch s.net {
            case .offline: return "网络断开，连上后自动恢复"
            case .connecting: return "正在连接…"
            case .reconnecting, .idle: return "正在重新连接…"
            case .open: break
            }
        }
        guard let v = s.view else { return "" }
        let me = s.me
        let opp = s.playerName(s.opponent)
        let m = Meta.current
        if v.isOver {
            let w = v.result?.winner
            return "\(w == nil ? "平局" : w == me ? "你赢了" : "\(s.playerName(w!)) 赢了") · 点这里看结果"
        }
        if v.phase == "respond", let pd = v.pending {
            let mine = pd.awaiting == me
            switch pd.action {
            case "auction": return s.options?.respond == nil ? "已出价，等 \(opp)" : "秘密竞价 · \(m.colorName(pd.color))"
            case "tycoon": return mine ? "贪婪大亨：吸血还是套现？" : "等 \(opp) 选择"
            case "sale": return "拍卖 · \(m.colorName(pd.color))"
            case "takeover": return mine ? "轮到你玩轮盘赌" : "\(s.playerName(pd.awaiting ?? s.opponent)) 在玩轮盘赌"
            case "gift": return mine ? "赌场礼赠：打开还是送出？" : "等 \(opp) 处理礼赠"
            default: return mine ? "轮到你回应" : "等 \(opp) 回应"
            }
        }
        if v.phase == "discard" {
            return v.turn.player == me ? "手牌太多，弃掉 \(v.discardNeed ?? 1) 张" : "\(opp) 在弃牌"
        }
        let bonus = v.turn.max > (v.rules?.playsPerTurn ?? 3)
        if v.turn.player == me {
            return bonus ? "背水一战 · 能出 \(v.turn.max) 张" : "你的回合 · 还能出 \(v.turn.playsLeft) 张"
        }
        if let p = s.info?.player(s.opponent), !p.online { return "对方离线，等对方回来" }
        return "\(opp) 的回合"
    }
}
