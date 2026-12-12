import SwiftUI
import UIKit

@main
struct MonopolyDealApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .onOpenURL { app.open($0) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { app.session?.wake() }
                    // 对局中不自动锁屏（锁屏会断开连接）
                    UIApplication.shared.isIdleTimerDisabled = phase == .active && app.session?.view != nil
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            switch app.screen {
            case .home:
                HomeView().transition(.opacity)
            case .code:
                CodeEntryView().transition(.move(edge: .bottom).combined(with: .opacity))
            case .scan:
                ScanView().transition(.opacity)
            case .room:
                if let s = app.session {
                    RoomView(session: s).transition(.opacity)
                } else {
                    HomeView()
                }
            }
        }
        .animation(.snappy(duration: 0.32), value: app.screen)
        .preferredColorScheme(.light)
    }
}

/// 进了房间以后：等人 / 匹配中 / 对局 / 出错
struct RoomView: View {
    @Environment(AppModel.self) private var app
    let session: GameSession

    var body: some View {
        Group {
            if let ended = session.ended {
                FatalView(ended: ended, roomId: session.roomId, session: session)
            } else if session.view != nil {
                GameScreen(session: session)
                    .onAppear {
                        app.sessionStarted()
                        UIApplication.shared.isIdleTimerDisabled = true
                    }
                    .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            } else if session.info?.isMatch == true || app.match != nil {
                MatchingView(session: session)
            } else {
                LobbyView(session: session)
            }
        }
        .animation(.snappy, value: session.view == nil)
    }
}
