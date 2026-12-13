import SwiftUI
import UIKit

// 顶部下拉面板（网页端 openDrawer / .dr-panel）：点信息条从顶上展开——左上「···」打开菜单、右上笑脸弹出快捷表情，
// 下面是发消息框，最下面的小拉把点一下或往上推收起；面板外面点一下也收起

struct DrawerPanel: View {
    let session: GameSession
    let table: TableState
    let size: CGSize
    let safe: EdgeInsets

    @State private var text = ""
    @State private var emotes = false
    @FocusState private var typing: Bool

    static let emojis = ["👍", "😂", "😮", "😭", "😤", "🎉", "😎", "🤔", "😱", "🙏", "🔥", "💰"]

    var body: some View {
        // 两栏（展开的 Duo / 横屏宽屏）时放在左栏正中（网页端 .dr-panel { left: 25%; width: min(440px, calc(50% - 折痕 / 2 - 20px)) }）
        let split = size.width >= 820 && size.width >= size.height * 1.25 && size.height >= 500
        let w = split ? min(440, size.width / 2 - 14 - 20) : min(460, size.width - safe.leading - safe.trailing - 20)
        let cx = split ? size.width * 0.25 : safe.leading + (size.width - safe.leading - safe.trailing) / 2
        let top = safe.top + 6
        ZStack(alignment: .topLeading) {
            Theme.ink.opacity(0.08)
                .contentShape(Rectangle())
                .onTapGesture { close() }
            panel
                .frame(width: w)
                .offset(x: cx - w / 2, y: top)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: -14)).combined(with: .scale(scale: 0.96, anchor: .top)),
                                        removal: .opacity.combined(with: .offset(y: -12))))
            if emotes {
                // 贴着笑脸按钮往下弹：右边和按钮右边对齐
                EmotePop { e in
                    session.emote(e)
                    Haptics.tap()
                    withAnimation(.easeOut(duration: 0.16)) { emotes = false }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { close() }
                }
                .fixedSize()
                .frame(width: EmotePop.width, alignment: .topLeading)
                .offset(x: max(8, cx + w / 2 - 12 - EmotePop.width), y: top + 10 + 40 + 10)
                .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .topTrailing)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: emotes)
    }

    private var panel: some View {
        VStack(spacing: 8) {
            HStack {
                CapButton(on: false, label: "更多设置") {
                    close()
                    table.open(.menu)
                } icon: {
                    MoreIcon().fill(Theme.ink).frame(width: 22, height: 22)
                }
                Spacer()
                CapButton(on: emotes, label: "快捷表情") {
                    Haptics.tap()
                    emotes.toggle()
                } icon: {
                    SmileIcon(color: emotes ? .white : Theme.ink).frame(width: 22, height: 22)
                }
            }
            HStack(spacing: 6) {
                TextField("发消息…", text: $text)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.ink)
                    .submitLabel(.send)
                    .focused($typing)
                    .onSubmit(send)
                Button(action: send) {
                    Text("发送")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Capsule().fill(Theme.wineGrad))
                }
                .buttonStyle(PressScale(scale: 0.95))
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .frame(height: 44)
            .background(Capsule().fill(Theme.mist))
            .overlay(Capsule().strokeBorder(Theme.wineHi.opacity(typing ? 0.35 : 0), lineWidth: 1.5))
            // 小拉把：点一下或往上推收起
            Capsule()
                .fill(Theme.ink.opacity(0.2))
                .frame(width: 36, height: 4)
                .frame(width: 72, height: 32)
                .contentShape(Rectangle())
                .padding(.vertical, -6)
                .onTapGesture { close() }
                .gesture(DragGesture(minimumDistance: 6).onChanged { g in if g.translation.height < -18 { close() } })
                .accessibilityLabel("收起")
                .accessibilityAddTraits(.isButton)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 4, trailing: 12))
        .background(
            RoundedRectangle(cornerRadius: 24, style: .circular)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 24, style: .circular).fill(Color.white.opacity(0.97)))
                .shadow(color: Theme.ink.opacity(0.18), radius: 18, y: 14)
                .overlay(RoundedRectangle(cornerRadius: 24, style: .circular).stroke(Theme.ink.opacity(0.05), lineWidth: 1))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("更多、表情和消息")
    }

    private func send() {
        let t = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        session.sendChat(t)
        text = ""
        Haptics.tap()
    }

    private func close() {
        typing = false
        emotes = false
        withAnimation(.easeOut(duration: 0.16)) { table.drawer = false }
    }
}

/// 面板顶上那两个 64×40 的浅灰胶囊按钮（网页端 .dr-cap）；展开着时黑底白图
struct CapButton<Icon: View>: View {
    let on: Bool
    let label: String
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Button(action: action) {
            icon()
                .frame(width: 64, height: 40)
                .background(Capsule().fill(on ? Theme.ink : Theme.mist))
        }
        .buttonStyle(PressScale(scale: 0.94))
        .accessibilityLabel(label)
    }
}

/// 快捷表情（网页端 .pop）：曜石黑的圆角面板，两排六个
struct EmotePop: View {
    let pick: (String) -> Void
    static let width: CGFloat = 6 * 48 + 5 * 2 + 12

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 2), count: 6), spacing: 2) {
            ForEach(DrawerPanel.emojis, id: \.self) { e in
                Button { pick(e) } label: {
                    Text(e).font(.system(size: 28)).frame(width: 48, height: 48)
                }
                .buttonStyle(PressScale(scale: 0.8))
                .accessibilityLabel("发送 \(e)")
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 28, style: .circular).fill(Theme.ink.opacity(0.97)).shadow(color: Theme.ink.opacity(0.3), radius: 22, y: 18))
    }
}

/// 网页端 ICON.more：三个圆点
struct MoreIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        for x in [5.0, 12, 19] { p.addEllipse(in: CGRect(x: (x - 2) * s, y: 10 * s, width: 4 * s, height: 4 * s)) }
        return p
    }
}

/// 网页端 ICON.smile：圆脸、两点眼睛、一道笑弧
struct SmileIcon: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            let s = g.size.width / 24
            ZStack {
                Circle().stroke(color, lineWidth: 1.9 * s).frame(width: 18 * s, height: 18 * s)
                Path { p in
                    p.move(to: CGPoint(x: 8.3 * s, y: 14.2 * s))
                    p.addQuadCurve(to: CGPoint(x: 15.7 * s, y: 14.2 * s), control: CGPoint(x: 12 * s, y: 18.2 * s))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.9 * s, lineCap: .round))
                Circle().fill(color).frame(width: 1.8 * s, height: 1.8 * s).position(x: 9 * s, y: 10 * s)
                Circle().fill(color).frame(width: 1.8 * s, height: 1.8 * s).position(x: 15 * s, y: 10 * s)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

// MARK: - 菜单（网页端 SHEETS.menu）

struct MenuSheet: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    let table: TableState
    @State private var haptics = Profile.haptics
    @State private var autoSort = Profile.autoSort
    @State private var sound = Profile.sound
    @State private var confirmResign = false

    var body: some View {
        let v = session.view
        let inGame = v != nil && v?.isOver == false
        SheetPage {
            SheetTitle(title: "菜单")
            VStack(spacing: 2) {
                MenuRow(title: "对局记录") { table.open(.log) }
                MenuRow(title: "聊天", detail: "聊天记录") { table.open(.chat) }
                if let v {
                    MenuRow(title: "弃牌堆 · \(v.discardCount) 张", detail: "牌堆剩 \(v.deckCount) 张") { table.open(.discardPile) }
                }
                MenuRow(title: "玩法速览") { table.open(.rules) }
                MenuRow(title: "自动理牌", detail: autoSort ? "开" : "关", on: autoSort) {
                    autoSort.toggle()
                    Profile.autoSort = autoSort
                }
                MenuRow(title: "声音", detail: sound ? "开" : "关", on: sound) {
                    sound.toggle()
                    Profile.sound = sound
                    if sound { SoundFX.shared.play("pop") }
                }
                MenuRow(title: "触感", detail: haptics ? "开" : "关", on: haptics) {
                    haptics.toggle()
                    Profile.haptics = haptics
                }
                if session.info?.isMatch != true {
                    MenuRow(title: Config.webPage == nil ? "复制房间号" : "复制邀请链接", detail: session.roomId) {
                        UIPasteboard.general.string = Config.webPage.map { "\($0)#\(session.roomId)" } ?? session.roomId
                        session.notice = GameSession.Notice(text: Config.webPage == nil ? "房间号已复制" : "邀请链接已复制", kind: .ok)
                        table.close()
                    }
                }
                Rectangle().fill(Theme.mist2).frame(height: 1).padding(.horizontal, 14).padding(.vertical, 8)
                if inGame, session.options?.canResign == true {
                    MenuRow(title: "认输", danger: true) { confirmResign = true }
                }
                MenuRow(title: "离开房间（可用房间号回来）") {
                    table.close()
                    app.leave()
                }
            }
            .padding(.horizontal, -10)
            .padding(.top, 8)
        } acts: {
            EmptyView()
        }
        .confirmationDialog("确定认输吗？", isPresented: $confirmResign, titleVisibility: .visible) {
            Button("认输", role: .destructive) { PlayFlow.send(.resign, session: session, table: table) }
        } message: {
            Text("这一局算对方赢")
        }
    }
}

/// 菜单里的一行（网页端 .menu button）：52 高、17 号字，右边灰字说明；开关开着时说明是酒红；认输是酒红字
struct MenuRow: View {
    let title: String
    var detail: String? = nil
    var on: Bool? = nil
    var danger = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack {
                Text(title).font(.system(size: 17)).foregroundStyle(danger ? Theme.wineHi : Theme.ink)
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.system(size: 15)).foregroundStyle(on == true ? Theme.wine : Theme.ink2) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityValue(on.map { $0 ? "开" : "关" } ?? "")
    }
}

struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(configuration.isPressed ? Theme.mist : .clear))
    }
}

// MARK: - 对局记录、聊天、弃牌堆、玩法

struct LogSheet: View {
    let session: GameSession

    var body: some View {
        SheetPage {
            SheetTitle(title: "对局记录")
            ScrollViewReader { r in
                VStack(alignment: .leading, spacing: 0) {
                    let lines = Array(session.log.suffix(200).enumerated())
                    if lines.isEmpty { Text("还没有记录。").font(.system(size: 15)).foregroundStyle(Theme.ink2) }
                    ForEach(lines, id: \.offset) { k, t in
                        let turn = t.hasPrefix("第 ") && t.contains(" 回合")
                        Text(t)
                            .font(.system(size: turn ? 12 : 15, weight: turn ? .heavy : .regular))
                            .foregroundStyle(turn ? Theme.ink2 : Theme.ink)
                            .padding(.top, turn ? 10 : 3)
                            .padding(.bottom, 3)
                            .fixedSize(horizontal: false, vertical: true)
                            .id(k)
                    }
                }
                .padding(.top, 8)
                .onAppear { r.scrollTo(max(0, min(200, session.log.count) - 1), anchor: .bottom) }
            }
        } acts: {
            EmptyView()
        }
    }
}

struct ChatSheet: View {
    let session: GameSession
    let table: TableState
    @State private var text = ""

    var body: some View {
        SheetPage {
            SheetTitle(title: "和 \(session.playerName(session.opponent)) 聊天")
            VStack(alignment: .leading, spacing: 8) {
                if session.chat.isEmpty { Text("还没有消息。").font(.system(size: 15)).foregroundStyle(Theme.ink2) }
                ForEach(session.chat.suffix(60)) { m in
                    let mine = m.seat == session.me
                    HStack {
                        if mine { Spacer(minLength: 40) }
                        Text(m.text)
                            .font(.system(size: 15))
                            .foregroundStyle(mine ? .white : Theme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 16, style: .circular).fill(mine ? AnyShapeStyle(Theme.wineGrad) : AnyShapeStyle(Theme.mist)))
                        if !mine { Spacer(minLength: 40) }
                    }
                }
            }
            .padding(.top, 8)
        } acts: {
            HStack(spacing: 8) {
                TextField("说点什么…", text: $text)
                    .font(.system(size: 16))
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(Capsule().fill(Theme.paper))
                    .overlay(Capsule().strokeBorder(Theme.mist2, lineWidth: 1.5))
                Button("发送", action: send)
                    .buttonStyle(.web(.primary, height: 48, fontSize: 17))
                    .fixedSize()
            }
        }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        session.sendChat(t)
        text = ""
    }
}

/// 弃牌堆（网页端 SHEETS.pile）：最上面是最近打出的牌
struct PileSheet: View {
    let session: GameSession

    var body: some View {
        let ids = Array((session.view?.discard ?? []).reversed())
        SheetPage {
            SheetTitle(title: "弃牌堆（\(ids.count) 张）", sub: "最上面是最近打出的牌。")
            if ids.isEmpty {
                Text("空的").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink2).padding(.top, 8)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                    ForEach(Array(ids.enumerated()), id: \.offset) { _, id in CardView(cardId: id, width: 72) }
                }
                .padding(.top, 8)
            }
        } acts: {
            EmptyView()
        }
    }
}

/// 玩法速览（网页端 SHEETS.rules 的基本那一组）
struct RulesSheet: View {
    let session: GameSession

    var body: some View {
        let need = session.view?.setsToWin ?? 3
        let rows = [
            "先凑齐 \(need) 套不同颜色的完整地产就赢。",
            "每回合摸 2 张（没手牌摸 5 张），最多出 3 张。",
            "钱和行动卡可以存银行；地产只能摆到桌上。",
            "被收钱时用银行或桌上的牌付，不找零；付出的地产归对方。",
            "「反对行动」能挡掉对方的行动卡，对方也能再挡回来。",
            "完整套上可以加「房屋」（租金 +3M），再加「旅馆」（再 +4M）。",
            "回合结束时手牌最多 7 张。",
            "点一下手牌看能怎么出（收租卡直接弹出 ×1–×5）。",
            "中间的圆盘：箭头指向轮到的人，下面的圆点是这回合还能出几张，外圈是回应倒计时。点它看对局记录。",
            "地产组下面的「差1→6M」：再来 1 张成套，成套后收租 6M。",
            "点顶部信息条：菜单、表情和消息。",
        ]
        SheetPage {
            SheetTitle(title: "玩法速览")
            Text("基本").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.ink2).padding(.top, 10)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { k, t in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(k + 1).").font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.ink2)
                        Text(t).font(.system(size: 15)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 6)
        } acts: {
            EmptyView()
        }
    }
}
