import SwiftUI
import Observation

/// 牌桌上只属于界面的状态：点开的那张手牌、打开的面板、弧形轨道滑到了哪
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
        /// 选目标时一组里不止一张能选：挑一张
        case setPick(seat: Int, setId: Int)
        /// 菜单（顶部下拉面板左上的「···」）：对局记录、聊天、弃牌堆、玩法、设置、认输、离开
        case menu
        case log
        case chat
        case discardPile
        case rules
        /// 结束页
        case result
    }

    var sheet: Sheet?
    /// 回应 / 弃牌面板被手动收起（网页端点主按钮再打开）
    var answerHidden = false
    /// 地产区放不下、滑着看时滑到了哪（"me" / "opp"：第一项中心的角度）。nil：按网页端，离整排正中最近的一组正对中线
    var scroll: [String: Double] = [:]
    /// 刚多出牌的那一组（"me" / "opp" → 原来顺序里的位置）：看不见就转过去
    var fresh: [String: Int] = [:]
    /// 点了收租卡：主按钮那里弹出倍率弧（×1 直接打出，×2–×5 赌一把），这张牌抬起来（网页端 S.pick）
    var pick: Int?
    /// 倍率弧上选了赌几倍、还要在面板里选颜色 / 翻倍：打开面板时先选好
    var betPreset = 0
    /// 在桌上选目标（网页端 S.target）：狡猾交易 / 强买强卖点一张地产，抢整套 / 清算 / 盖房屋旅馆点一组
    var target: TargetMode?
    /// 顶部下拉面板开着没有
    var drawer = false
    /// 砸在屏幕正中的大字（反对行动！、清算！……）
    var stamp: StampInfo?

    func open(_ s: Sheet) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { sheet = s }
        Haptics.tap()
    }

    func close() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { sheet = nil }
    }
}

/// 在桌上选目标：能选的那组 / 那张亮起来，别的变淡；主按钮换成「取消选择」，顶栏写着要选什么
struct TargetMode: Equatable {
    var cardId: Int
    var kind: String
    /// true：点一组（抢整套、清算、盖房屋旅馆）；false：点一张地产（狡猾交易、强买强卖）
    var bySet: Bool
    /// 在谁那边选
    var owner: Int
    var valid: Set<Int>
    /// 强买强卖：先选自己要交出的（give），再选对方的（take）
    var step: String? = nil
    var take: [Int] = []
    var give: Int? = nil
    var prompt: String
}

/// 对局页（网页端 gameHTML）：从上到下——顶部信息条 → 对方地产区（弧形，和自己这块互为镜像）→ 中间一排（两边颜色格、
/// 中央回合指示器）→ 自己的地产区 → 扇形手牌 → 主按钮。排版全照网页端（DealCore 的 TableLayout）。
/// 展开的 Duo / 横屏宽屏分两栏：左栏牌桌，右栏手牌和主按钮（不放对局记录，上面空着的地方放点开的牌）
struct GameScreen: View {
    let session: GameSession
    @State private var table = TableState()
    /// 上一次更新之前的局面（放音效、比较凑齐了几套用）
    @State private var lastView: GameView?

    var body: some View {
        GeometryReader { outer in
            let safe = outer.safeAreaInsets
            GeometryReader { g in
                let size = g.size
                // 网页端：@media (min-width: 820px) and (min-aspect-ratio: 5/4) and (min-height: 500px)
                let split = size.width >= 820 && size.width >= size.height * 1.25 && size.height >= 500
                ZStack(alignment: .topLeading) {
                    Theme.paper
                    WebTable(session: session, table: table, size: size, safe: safe, split: split)
                    if split {
                        let paneW = (size.width - max(10, safe.leading) - max(10, safe.trailing) - 28) / 2
                        CardPreview(session: session, table: table)
                            .frame(width: paneW, height: max(0, size.height * 0.45))
                            .offset(x: max(10, safe.leading) + paneW + 28, y: safe.top + 12)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            .ignoresSafeArea()
        }
        .overlay {
            // 印章（网页端 .stamp，在屏幕 40% 高处）
            GeometryReader { g in
                if let st = table.stamp {
                    StampView(stamp: st)
                        .id(st.id)
                        .position(x: g.size.width / 2, y: (g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom) * 0.4 - g.safeAreaInsets.top)
                        .transition(.opacity)
                        .task(id: st.id) {
                            try? await Task.sleep(for: .seconds(1.5))
                            if table.stamp?.id == st.id { withAnimation(.easeOut(duration: 0.25)) { table.stamp = nil } }
                        }
                }
            }
            .allowsHitTesting(false)
        }
        .overlay { GameSheets(session: session, table: table) }
        .overlay {
            // 顶部下拉面板（网页端 z-index 44，压在面板上面）
            if table.drawer {
                GeometryReader { outer in
                    let safe = outer.safeAreaInsets
                    GeometryReader { g in
                        DrawerPanel(session: session, table: table, size: g.size, safe: safe)
                    }
                    .ignoresSafeArea()
                }
                .transition(.opacity)
            }
        }
        .onChange(of: session.options?.respond?.pendingId) { _, new in
            if new != nil { table.answerHidden = false; table.sheet = nil }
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
        .onChange(of: session.view?.turn.number) { _, _ in
            // 换了回合：没选完的目标、倍率弧都收起
            table.target = nil
            table.pick = nil
        }
        .onChange(of: ZoneIds(session.view?.players[safe: session.me])) { old, new in freshen("me", old, new) }
        .onChange(of: ZoneIds(session.view?.players[safe: session.opponent])) { old, new in freshen("opp", old, new) }
        .onChange(of: session.view?.players[safe: session.me]?.hand ?? []) { _, ids in
            // 选目标用的那张牌已经不在手里：退出选目标
            if let t = table.target, !ids.contains(t.cardId) { table.target = nil }
        }
        .onChange(of: session.batch?.serial) { _, _ in
            if let b = session.batch { TableFX.run(b, old: lastView, session: session, table: table) }
            lastView = session.view
        }
        .onChange(of: session.notice?.id) { _, _ in
            if session.notice?.kind == .error { SoundFX.shared.play("error"); Haptics.error() }
        }
        .onAppear { lastView = session.view }
    }
}

extension GameScreen {
    /// 一块里刚多出牌的一两组（打出 / 抢来）：记下来，看不见就转过去（网页端 layoutArcs 里的 fresh）。整桌都是新的（开局）就不管
    private func freshen(_ key: String, _ old: ZoneIds, _ new: ZoneIds) {
        let seen = Set(old.groups.flatMap { $0 })
        guard !seen.isEmpty else { return }
        let hits = new.groups.indices.filter { k in new.groups[k].contains { !seen.contains($0) } }
        guard let k = hits.last, hits.count <= 2 else { return }
        table.scroll[key] = nil
        table.fresh[key] = k
    }
}

/// 一块里各组（银行、各组地产、散落建筑，和桌上同一个顺序）有哪些牌
struct ZoneIds: Equatable {
    var groups: [[Int]]
    init(_ p: PlayerView?) {
        groups = TableEntries.of(p).map(\.ids)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - 顶部信息条

/// 一整条胶囊（网页端 .tb-info）：平时说这一刻的状态（轮到谁、要做什么、连接情况），有提示时换成提示——
/// 提示是曜石黑底香槟字，出错是酒红底白字。下沿一道小横条：点开是下拉面板（设置、表情、聊天）
struct TopBar: View {
    let session: GameSession
    let table: TableState

    var body: some View {
        let n = session.notice
        let hint = table.target?.prompt ?? (PlayFlow.pickOn(session, table) ? table.pick.flatMap { PlayFlow.pickHint($0, session: session) } : nil)
        let tone: StageText.Tone = n.map { $0.kind == .error ? .err : .note } ?? (hint != nil ? .base : StageText.tone(session))
        let text = n?.text ?? hint ?? StageText.line(session)
        let fg = fg(tone)
        Button {
            if session.view?.isOver == true {
                table.open(.result)
            } else {
                Haptics.tap()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { table.drawer = true }
            }
        } label: {
            ZStack(alignment: .top) {
                Text(text)
                    .font(.system(size: 14, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentTransition(.opacity)
                RoundedRectangle(cornerRadius: 2).fill(fg.opacity(0.18)).frame(width: 26, height: 3).offset(y: 37)
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { background(tone) }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .circular))
            .shadow(color: Theme.ink.opacity(0.1), radius: 7, y: 4)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .circular).stroke(Theme.ink.opacity(0.05), lineWidth: 1).padding(-0.5))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.2), value: text)
        .task(id: n?.id) {
            guard let n else { return }
            try? await Task.sleep(for: .seconds(n.kind == .error ? 3 : 2.4))
            if session.notice?.id == n.id { session.notice = nil }
        }
        .accessibilityHint(session.view?.isOver == true ? "点开看结果" : "点开：更多、表情和消息")
        .accessibilityIdentifier("topbar")
    }

    @ViewBuilder
    private func background(_ t: StageText.Tone) -> some View {
        switch t {
        case .err: Theme.wineGrad
        case .note: Theme.ink
        default: Rectangle().fill(.ultraThinMaterial).overlay(Color.white.opacity(0.94))
        }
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
