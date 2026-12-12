import SwiftUI
import UIKit
import DealCore

/// 开好房间、等朋友（v12 Lobby）：粒子云让朋友扫，旁边是房间号；分享邀请、复制房间号、请 AI 来玩
struct LobbyView: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    @State private var cloud: PairCloudCode?
    @State private var copied = false

    private var invite: String {
        var t = "来玩 Monopoly Deal！房间号 \(session.roomId)：打开 App 扫我屏幕上的粒子云，或者输这个房间号。"
        if let web = Config.webPage { t += "\n网页版：\(web)#\(session.roomId)" }
        return t
    }

    var body: some View {
        GeometryReader { g in
            let small = g.size.height < 700
            VStack(spacing: 0) {
                HStack {
                    RoundIconButton(symbol: "xmark", label: "离开房间") { app.leave() }
                    Spacer()
                }
                .padding(.top, 8)
                PageTitle(title: "让朋友扫一扫", subtitle: "打开 App，点「扫粒子码」对准这里", size: 24).padding(.top, small ? 4 : 12)
                Spacer(minLength: 8)
                ZStack {
                    Circle().fill(Theme.paper).shadow(color: .black.opacity(0.3), radius: 24, y: 16)
                    if PairCloudRenderer.canShow {
                        PairCloudView(code: cloud).clipShape(Circle()).padding(12)
                    }
                }
                .frame(width: small ? 190 : 232, height: small ? 190 : 232)
                .accessibilityLabel("房间粒子码")
                Text("或者告诉他房间号").font(.ui(13, .bold)).foregroundStyle(Theme.muted).padding(.top, small ? 14 : 26)
                CodeTiles(code: session.roomId).padding(.top, 10)
                HStack(spacing: 10) {
                    Avatar(name: Profile.displayName, seat: 0, size: 30)
                    Text("你").font(.ui(14, .black))
                    Text("VS").font(.num(14)).foregroundStyle(Theme.muted).padding(.horizontal, 4)
                    if let opp = session.info?.player(session.opponent) {
                        Avatar(name: opp.name, seat: 1, size: 30, online: opp.online)
                        Text(opp.name).font(.ui(14, .black))
                    } else {
                        Circle().strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [4, 3])).frame(width: 30, height: 30)
                        Text("等朋友加入").font(.ui(14, .black)).foregroundStyle(Theme.muted)
                        WaitingDots()
                    }
                }
                .foregroundStyle(.white)
                .padding(.top, small ? 14 : 24)
                Spacer(minLength: 12)
                ShareLink(item: invite) {
                    Label("分享邀请", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.chunky(.primary, height: 58))
                TextLinks(items: [
                    (copied ? "已复制" : "复制房间号", {
                        UIPasteboard.general.string = session.roomId
                        copied = true
                        Haptics.success()
                    }),
                    ("请 AI 来玩", { Task { await app.callBot() } }),
                ])
                .padding(.top, 10)
                .padding(.bottom, small ? 4 : 16)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(FeltBackground())
        .overlay(alignment: .top) { SessionNotice(session: session) }
        .task(id: session.roomId) { await makeCloud() }
    }

    /// 粒子码：房间号 + 随机数（每次进来都换一团），纹理在后台线程上算
    private func makeCloud() async {
        guard let spec = PairSpec.shared, let pair = RoomPairCode.encode(room: session.roomId, nonce: RoomPairCode.randomNonce()) else { return }
        let id = pair.id, secret = pair.secret
        let bytes = await Task.detached(priority: .userInitiated) { PairCodec.codeTexture(id: id, secret: secret, spec: spec) }.value
        cloud = PairCloudCode(id: id, secret: secret, size: spec.codeGrid, bytes: bytes)
    }
}

/// 全球匹配：正在找对手（v12 Matching）。排队超过几秒还没真人就请 AI 入座
struct MatchingView: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    @State private var ripple = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                RoundIconButton(symbol: "xmark", label: "取消匹配") { Task { await app.cancelMatch() } }
                Spacer()
            }
            .padding(.top, 8)
            Spacer()
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Color.white.opacity(0.7), lineWidth: 3)
                        .frame(width: 240, height: 240)
                        .scaleEffect(ripple ? 1.6 : 0.4)
                        .opacity(ripple ? 0 : 0.9)
                        .animation(.easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(i) * 0.8), value: ripple)
                }
                Text(String(Profile.displayName.prefix(1)))
                    .font(.ui(40, .black))
                    .foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .background(Circle().fill(Color(hex: 0x43c97f)))
                    .overlay(Circle().strokeBorder(Theme.navy, lineWidth: 4))
                    .background(Circle().fill(Theme.navy).offset(y: 6))
            }
            .frame(height: 260)
            .onAppear { ripple = true }
            PageTitle(title: app.match?.botCalled == true ? "AI 对手正在入座" : "正在为你找对手").padding(.top, 20)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let secs = Int(ctx.date.timeIntervalSince(app.match?.start ?? ctx.date))
                Text(String(format: "%d:%02d", secs / 60, secs % 60))
                    .font(.num(30))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }
            .padding(.top, 14)
            tip.padding(.top, 28)
            Spacer()
            VStack(spacing: 12) {
                Button("请 AI 来玩") { Task { await app.callBot() } }
                    .buttonStyle(.chunky(.secondary, height: 56))
                    .disabled(app.match?.botCalled == true)
                Button("取消") { Task { await app.cancelMatch() } }
                    .font(.ui(16, .heavy))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(FeltBackground())
        .overlay(alignment: .top) { SessionNotice(session: session) }
    }

    private var tip: some View {
        HStack(spacing: 14) {
            if let id = Meta.current.cards.first(where: { $0.action == "justSayNo" })?.id {
                CardView(cardId: id, width: 54, shadow: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("等的时候看一眼").font(.ui(12, .heavy)).foregroundStyle(Theme.muted)
                Text("「反对行动」也能被反对，留一张压箱底").font(.ui(14, .black)).foregroundStyle(.white)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.1)))
    }
}

/// 出错页（v12 Fatal）：房间没了 / 座位凭证失效 / 这一局在别的设备上打开了
struct FatalView: View {
    @Environment(AppModel.self) private var app
    let ended: GameSession.Ended
    let roomId: String
    let session: GameSession

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                CardView(cardId: nil, width: 78).rotationEffect(.degrees(-18)).offset(x: -50, y: -10)
                CardView(cardId: nil, width: 78).rotationEffect(.degrees(14)).offset(x: 50, y: -20)
                CardView(cardId: nil, width: 78).rotationEffect(.degrees(-3)).offset(y: 14)
            }
            .frame(height: 190)
            PageTitle(title: title, subtitle: message, size: 24).padding(.top, 36)
            Text(roomId)
                .font(.num(12))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .padding(.top, 16)
            Spacer()
            VStack(spacing: 12) {
                if ended == .replaced {
                    Button("在这里继续") { session.takeOver() }.buttonStyle(.chunky(.primary, height: 58))
                } else {
                    Button("再开一个房间") { Task { app.leave(); await app.createRoom() } }.buttonStyle(.chunky(.primary, height: 58))
                }
                Button("回首页") { app.leave() }.buttonStyle(.chunky(.secondary, height: 54))
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(FeltBackground())
        .onAppear {
            if case .fatal = ended { Profile.forget(roomId) }
        }
    }

    private var title: String {
        switch ended {
        case .replaced: return "这一局在别处打开了"
        case .fatal(let code, _): return code == "BAD_TOKEN" ? "座位凭证失效了" : "这个房间已经关了"
        }
    }

    private var message: String {
        switch ended {
        case .replaced: return "一个座位只能在一处玩。要在这台设备上继续吗？"
        case .fatal(let code, let m):
            if code == "BAD_TOKEN" { return "这个座位已在别的设备上重新加入。请在那里继续，或者重新开一局。" }
            return m.isEmpty ? "房间不存在或已过期" : m
        }
    }
}

/// 会话的提示条（重连、出错），几秒后自己收起
struct SessionNotice: View {
    let session: GameSession

    var body: some View {
        ZStack {
            if let n = session.notice {
                NoticeBanner(notice: n)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { session.notice = nil }
                    .task(id: n.id) {
                        try? await Task.sleep(for: .seconds(n.kind == .error ? 3.2 : 2.4))
                        if session.notice?.id == n.id { session.notice = nil }
                    }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: session.notice?.id)
    }
}
