import SwiftUI
import Observation

/// 牌桌上只属于界面的状态：选中的手牌、打开的面板
@MainActor
@Observable
final class TableState {
    enum Panel: Equatable {
        /// 打出一张牌之前要选的东西（颜色、租金翻倍、赌一把、目标……）
        case play(Int)
        /// 看某人的银行
        case bank(Int)
        /// 调整自己桌上的一张地产（多功能地产换颜色）
        case move(Int)
        case menu
        case chat
    }

    var selected: Int?
    var panel: Panel?
    /// 看牌（长按放大）
    var detail: Int?

    func select(_ id: Int?) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) { selected = selected == id ? nil : id }
        Haptics.select()
    }
}

/// 对局页。iPhone（含 Duo 合上的外屏）是一列；Duo 展开、iPad 这种宽屏分成两栏：左边桌面，右边手牌和操作（v12 DuoInner），
/// 中间留出折痕那一条（D11：重要元素避开中间）
struct GameScreen: View {
    let session: GameSession
    @State private var table = TableState()

    var body: some View {
        GeometryReader { g in
            let wide = g.size.width >= 600 && g.size.width > g.size.height * 0.8
            ZStack {
                if wide {
                    WideTable(session: session, table: table, size: g.size)
                } else {
                    PhoneTable(session: session, table: table, size: g.size)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .background(FeltBackground())
        .overlay { GameOverlays(session: session, table: table) }
        .overlay(alignment: .top) { SessionNotice(session: session) }
        .overlay(alignment: .top) { EventToasts(session: session) }
        .onChange(of: session.options?.hand.map(\.cardId) ?? []) { _, ids in
            // 选中的那张已经不在手里（打出去了、被弃了）：取消选中
            if let s = table.selected, !ids.contains(s) { table.selected = nil }
        }
        .onChange(of: session.options?.respond?.pendingId) { _, new in
            if new != nil { table.panel = nil }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: session.batch?.serial)
    }
}

/// iPhone 竖屏：对手 → 对手的地产 → 牌堆 / 回合 / 弃牌堆 → 我的地产 → 手牌 → 操作条
struct PhoneTable: View {
    let session: GameSession
    let table: TableState
    let size: CGSize

    var body: some View {
        let m = TableMetrics(width: size.width, height: size.height)
        VStack(spacing: 0) {
            OpponentHeader(session: session, table: table)
                .padding(.horizontal, 16)
                .frame(height: 44)
                .padding(.top, 4)
            PropertyRow(session: session, table: table, player: session.opponent, cardWidth: m.oppCard, height: m.oppRowHeight)
                .padding(.horizontal, 12)
            Spacer(minLength: 4)
            CenterStrip(session: session, table: table, cardWidth: m.centerCard)
                .padding(.horizontal, 20)
            Spacer(minLength: 4)
            MyHeader(session: session, table: table)
                .padding(.horizontal, 16)
            PropertyRow(session: session, table: table, player: session.me, cardWidth: m.myCard, height: m.myRowHeight)
                .padding(.horizontal, 12)
            HandRow(session: session, table: table, cardWidth: m.handCard)
                .frame(height: m.handCard / Theme.cardRatio + 28)
                .padding(.top, 6)
            Dock(session: session, table: table)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
        }
    }
}

/// 宽屏（Duo 展开、iPad）：左栏桌面、右栏对手条 + 选中的牌 + 手牌 + 操作条，中间一条折痕
struct WideTable: View {
    let session: GameSession
    let table: TableState
    let size: CGSize

    var body: some View {
        let gutter: CGFloat = 40
        let col = (size.width - gutter) / 2
        let m = TableMetrics(width: col, height: size.height)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text("\(session.playerName(session.opponent)) 的地产")
                    .font(.ui(13, .black))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                PropertyRow(session: session, table: table, player: session.opponent, cardWidth: m.oppCard * 1.08, height: m.oppRowHeight * 1.08)
                    .padding(.horizontal, 12)
                Spacer(minLength: 6)
                CenterStrip(session: session, table: table, cardWidth: m.centerCard)
                    .padding(.horizontal, 20)
                Spacer(minLength: 6)
                MyHeader(session: session, table: table).padding(.horizontal, 16)
                PropertyRow(session: session, table: table, player: session.me, cardWidth: m.myCard * 1.08, height: m.myRowHeight * 1.08)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
            .frame(width: col)

            // 折痕：一条若有若无的阴影
            LinearGradient(colors: [.clear, Theme.shade.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: gutter)
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                OpponentHeader(session: session, table: table)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .padding(.top, 10)
                SelectedPreview(session: session, table: table)
                    .frame(maxHeight: .infinity)
                    .padding(.horizontal, 16)
                HandRow(session: session, table: table, cardWidth: min(84, col * 0.2))
                    .frame(height: min(84, col * 0.2) / Theme.cardRatio + 28)
                Dock(session: session, table: table)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
            .frame(width: col)
        }
    }
}

/// 按屏幕大小定牌的尺寸（以 390 × 760 的 iPhone 竖屏为准：对手的牌 46 宽、我的 52、手牌 88）
struct TableMetrics {
    let width: CGFloat
    let height: CGFloat

    private var k: CGFloat { min(width / 390, max(0.78, height / 760)) }
    var oppCard: CGFloat { (46 * k).rounded() }
    var myCard: CGFloat { (52 * k).rounded() }
    var handCard: CGFloat { min(96, (88 * min(width / 390, max(0.8, height / 760))).rounded()) }
    var centerCard: CGFloat { (50 * k).rounded() }
    /// 一列地产最高能叠几张：按 4 张（车站）+ 房子留高度
    var oppRowHeight: CGFloat { oppCard / Theme.cardRatio * (1 + 0.222 * 3) + 22 }
    var myRowHeight: CGFloat { myCard / Theme.cardRatio * (1 + 0.222 * 3) + 22 }
}
