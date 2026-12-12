import SwiftUI

// MARK: - 结算

/// 对局结束：赢了金光 + 三套整套；输了也给个台阶下；再来一局（双方都点了才开）
struct ResultLayer: View {
    @Environment(AppModel.self) private var app
    let session: GameSession
    @State private var appear = false

    var body: some View {
        let v = session.view
        let r = v?.result
        let won = r?.winner == session.me
        let draw = r?.winner == nil
        let me = v?.players[safe: session.me]
        let winner = r?.winner.flatMap { v?.players[safe: $0] }
        ZStack {
            (won ? Color(hex: 0x0c2a20) : Color(hex: 0x0c0a28)).opacity(0.86).ignoresSafeArea()
            if won { Glow(color: Theme.gold.opacity(0.35), size: 520).offset(y: -120) }
            VStack(spacing: 0) {
                Spacer()
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach((winner?.sets ?? []).filter(\.full).prefix(3)) { s in
                        SetStack(set: s, cardWidth: 58)
                    }
                }
                .scaleEffect(appear ? 1 : 0.6)
                .opacity(appear ? 1 : 0)
                Text(draw ? "平局" : won ? "你赢了！" : "\(session.playerName(r?.winner ?? session.opponent)) 赢了")
                    .font(.ui(40, .black))
                    .foregroundStyle(won ? Theme.goldLight : .white)
                    .padding(.top, 26)
                    .scaleEffect(appear ? 1 : 0.5)
                Text(reason(r, won: won))
                    .font(.ui(15, .bold))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 10)
                if let s = session.info?.score, s.count == 2 {
                    HStack(spacing: 14) {
                        Text("你").font(.ui(15, .black))
                        Text("\(s[session.me]) : \(s[session.opponent])").font(.num(34))
                        Text(session.playerName(session.opponent)).font(.ui(15, .black))
                    }
                    .foregroundStyle(.white)
                    .padding(.top, 18)
                }
                if let stake = r?.stake, stake > 1 {
                    Text("这局 ×\(stake)").font(.ui(13, .heavy)).foregroundStyle(Theme.goldLight).padding(.top, 6)
                }
                if let me, !won {
                    Text("你集齐了 \(me.fullCount) 套，银行里还有 \(money(me.bankTotal))").font(.ui(13, .bold)).foregroundStyle(Theme.muted).padding(.top, 10)
                }
                Spacer()
                VStack(spacing: 12) {
                    let mine = session.info?.rematch[safe: session.me] == true
                    let theirs = session.info?.rematch[safe: session.opponent] == true
                    if theirs && !mine {
                        Text("\(session.playerName(session.opponent)) 想再来一局").font(.ui(14, .black)).foregroundStyle(Theme.goldLight)
                    }
                    Button(mine ? "等 \(session.playerName(session.opponent)) 同意…" : "再来一局") {
                        Haptics.tap()
                        session.rematch()
                    }
                    .buttonStyle(.chunky(.primary, height: 60))
                    .disabled(mine)
                    Button("回首页") { app.leave() }.buttonStyle(.chunky(.secondary, height: 54))
                }
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
        }
        .onAppear {
            if won { Haptics.success() } else { Haptics.warning() }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6).delay(0.15)) { appear = true }
            if session.info?.isMatch == true, let w = r?.winner {
                Profile.recordMatch(won: w == session.me, key: "\(session.roomId)#\(session.info?.round ?? 0)")
            }
        }
    }

    private func reason(_ r: GameResult?, won: Bool) -> String {
        switch r?.reason {
        case "sets": return won ? "集齐 \(session.view?.setsToWin ?? 3) 套整套" : "对方先集齐了 \(session.view?.setsToWin ?? 3) 套"
        case "resign": return won ? "对方认输了" : "你认输了"
        case "fold": return won ? "对方不跟加注" : "没跟加注"
        case "stalemate": return "好几轮都没人动，按桌面价值判定"
        case "turns": return "回合数到了，按桌面价值判定"
        default: return ""
        }
    }
}

// MARK: - 事件提示

/// 对局里发生的事（服务器给的中文日志），在顶部轻轻滑过：一次最多两行，断线补课的一大串不播
struct EventToasts: View {
    let session: GameSession
    @State private var lines: [Line] = []

    struct Line: Identifiable, Equatable {
        let id = UUID()
        let text: String
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(lines) { l in
                Text(l.text)
                    .font(.ui(13, .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.navy.opacity(0.82)))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 58)
        .padding(.horizontal, 24)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: lines)
        .onChange(of: session.batch?.serial) { _, _ in
            guard let b = session.batch, !b.quiet, !b.lines.isEmpty else { return }
            let new = b.lines.suffix(2).map { Line(text: $0) }
            lines = Array((lines + new).suffix(2))
            for l in new {
                Task {
                    try? await Task.sleep(for: .seconds(2.8))
                    lines.removeAll { $0.id == l.id }
                }
            }
        }
    }
}
