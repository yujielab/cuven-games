import SwiftUI
import UIKit
import DealCore

/// 房间建好了（网页端 lobby）：网页上是二维码，App 里换成粒子码——对方用 App 一扫就进来；下面是房间号、复制、
/// 「对方加入后会自动开局」、离开房间。另外可以请 AI 来玩
struct LobbyView: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    @State private var cloud: PairCloudCode?
    @State private var copied = false

    private var invite: String {
        var t = "来玩 Monopoly Deal！房间号 \(session.roomId)：打开 App 扫我屏幕上的粒子码，或者输这个房间号。"
        if let web = Config.webPage { t += "\n\(web)#\(session.roomId)" }
        return t
    }

    var body: some View {
        WebPage {
            H2(text: "房间建好了").padding(.top, 12)
            Lede(text: "让对方用 App 扫这团粒子，或者把房间号发给他。")
            ZStack {
                Circle().fill(Theme.mist)
                if PairCloudRenderer.canShow {
                    PairCloudView(code: cloud).clipShape(Circle()).padding(10)
                }
            }
            .frame(width: 220, height: 220)
            .padding(.vertical, 8)
            .accessibilityLabel("房间粒子码")
            RoomCodeText(code: session.roomId).padding(.top, 4)
            HStack(spacing: 10) {
                Button(copied ? "已复制" : "复制房间号") {
                    UIPasteboard.general.string = session.roomId
                    copied = true
                    Haptics.success()
                }
                .buttonStyle(.mist)
                ShareLink(item: invite) { Text("分享邀请") }
                    .buttonStyle(.mist)
            }
            .padding(.top, 4)
            HStack(spacing: 8) {
                if let opp = session.info?.player(session.opponent) {
                    Circle().fill(Theme.emerald).frame(width: 7, height: 7)
                    Text("\(opp.name) 来了，马上开局").font(.ui(14)).foregroundStyle(Theme.ink2)
                } else {
                    Circle().fill(Theme.emerald.opacity(0.5)).frame(width: 7, height: 7)
                    Text("对方加入后会自动开局").font(.ui(14)).foregroundStyle(Theme.ink2)
                    WaitingDots()
                }
            }
            .padding(.top, 6)
            HStack(spacing: 4) {
                LinkButton(title: "请 AI 来玩") { Task { await app.callBot() } }
                LinkButton(title: "离开房间") { app.leave() }
            }
        }
        .overlay(alignment: .top) { SessionToast(session: session) }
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

/// 正在匹配全球玩家（网页端 matching）：酒红圆章 + 金色波纹、等了几秒、取消匹配。排队几秒还没真人就自动请 AI 入座
struct MatchingView: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    @State private var ripple = false

    var body: some View {
        WebPage(spacing: 14) {
            ZStack {
                ForEach(0..<2, id: \.self) { i in
                    Circle()
                        .stroke(Theme.goldLine.opacity(0.7), lineWidth: 1.5)
                        .frame(width: 140, height: 140)
                        .scaleEffect(ripple ? 1.15 : 0.7)
                        .opacity(ripple ? 0 : 0.9)
                        .animation(.easeOut(duration: 2).repeatForever(autoreverses: false).delay(Double(i)), value: ripple)
                }
                Circle().fill(Theme.goldHi.opacity(0.35)).frame(width: 100, height: 100)
                Circle().fill(Theme.wineGrad).frame(width: 76, height: 76)
                    .overlay(Image(systemName: "globe").font(.system(size: 32, weight: .semibold)).foregroundStyle(.white))
                    .shadow(color: Theme.wine.opacity(0.35), radius: 14, y: 8)
            }
            .frame(height: 170)
            .padding(.top, 60)
            .onAppear { ripple = true }
            H2(text: app.match?.botCalled == true ? "AI 对手正在入座" : "正在匹配全球玩家")
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let secs = max(0, Int(ctx.date.timeIntervalSince(app.match?.start ?? ctx.date)))
                HStack(spacing: 6) {
                    Text("已等待")
                    Text("\(secs)")
                        .font(.num(15, .bold))
                        .foregroundStyle(.white)
                        .frame(minWidth: 24, minHeight: 24)
                        .padding(.horizontal, secs >= 10 ? 4 : 0)
                        .background(Capsule().fill(Theme.wine))
                    Text("秒")
                }
                .font(.ui(17))
                .foregroundStyle(Theme.ink2)
            }
            HStack(spacing: 8) {
                Spinner()
                Text("有人同时在匹配就会和你配对").font(.ui(15)).foregroundStyle(Theme.ink2)
            }
            LinkButton(title: "取消匹配") { Task { await app.cancelMatch() } }.padding(.top, 6)
        }
        .overlay(alignment: .top) { SessionToast(session: session) }
    }
}

/// 出错页（网页端 fatal）：标题、说明、一个酒红主按钮，下面回到首页
struct FatalView: View {
    @Environment(AppModel.self) private var app
    let ended: GameSession.Ended
    let roomId: String
    let session: GameSession

    var body: some View {
        WebPage(spacing: 16) {
            H2(text: title).padding(.top, 120)
            Lede(text: message)
            if ended == .replaced {
                Button("在这里继续") { session.takeOver() }.buttonStyle(.wine).padding(.top, 8)
                LinkButton(title: "回到首页") { app.leave() }
            } else {
                Button("回到首页") { app.leave() }.buttonStyle(.wine).padding(.top, 8)
            }
        }
        .onAppear {
            if case .fatal = ended { Profile.forget(roomId) }
        }
    }

    private var title: String {
        switch ended {
        case .replaced: return "这一局在别的地方打开了"
        case .fatal(let code, _): return code == "BAD_TOKEN" ? "座位凭证失效了" : "房间不存在或已过期"
        }
    }

    private var message: String {
        switch ended {
        case .replaced: return "一个座位只能在一处玩。要在这里继续吗？"
        case .fatal(let code, let m):
            if code == "BAD_TOKEN" { return "这个座位已在别的设备上重新加入。请在那里继续，或重新打开邀请。" }
            return m.isEmpty ? "房间 24 小时没人进来会自动清理。" : m
        }
    }
}
