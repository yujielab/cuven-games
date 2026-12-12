import SwiftUI

/// 首页（v12 Home）：头像和名字、一扇牌、字标、「继续对局」、匹配 / 开房间两个大按钮、扫粒子码 / 输房间号
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var renaming = false
    @State private var draftName = ""
    @State private var settings = false

    var body: some View {
        GeometryReader { g in
            let compact = g.size.height < 700
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: compact ? 4 : 12)
                ZStack {
                    Glow(size: 380)
                    HeroFan(cardWidth: compact ? 74 : 92)
                }
                .frame(height: compact ? 150 : 200)
                Logo(size: compact ? 36 : 44).padding(.top, compact ? 6 : 14)
                Text("双人卡牌对战")
                    .font(.ui(14, .bold))
                    .tracking(2)
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 14)
                Spacer(minLength: 12)
                if let r = app.resumable { resumeButton(r).padding(.bottom, 16) }
                VStack(spacing: 12) {
                    Button {
                        Haptics.tap()
                        Task { await app.quickMatch() }
                    } label: {
                        HStack(spacing: 8) {
                            if app.working { ProgressView().tint(Theme.navy) }
                            Text("和全球玩家匹配")
                        }
                    }
                    .buttonStyle(.chunky(.primary, height: 60))
                    Button("创建房间，邀请朋友") {
                        Haptics.tap()
                        Task { await app.createRoom() }
                    }
                    .buttonStyle(.chunky(.secondary, height: 56))
                }
                .disabled(app.working)
                TextLinks(items: [
                    ("扫粒子码", { app.error = nil; app.screen = .scan }),
                    ("输房间号", { app.error = nil; app.screen = .code }),
                ])
                .padding(.top, 14)
                Spacer(minLength: compact ? 8 : 24)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(FeltBackground())
        .overlay(alignment: .top) {
            if let e = app.error {
                NoticeBanner(notice: .init(text: e, kind: .error))
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .onTapGesture { app.error = nil }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: app.error)
        .alert("你的名字", isPresented: $renaming) {
            TextField("最多 16 个字", text: $draftName)
            Button("好") { if !draftName.trimmingCharacters(in: .whitespaces).isEmpty { app.name = draftName } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("对手会看到这个名字")
        }
        .sheet(isPresented: $settings) { SettingsSheet().presentationDetents([.medium]) }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                draftName = app.name
                renaming = true
            } label: {
                HStack(spacing: 10) {
                    Avatar(name: app.name, seat: 0, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(.ui(15, .black)).foregroundStyle(.white)
                        Text("点这里改名字").font(.ui(11, .bold)).foregroundStyle(Theme.muted)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("名字：\(app.name)，点按改名")
            Spacer()
            RoundIconButton(symbol: "gearshape.fill", label: "设置") { settings = true }
        }
        .frame(height: 44)
        .padding(.top, 8)
    }

    private func resumeButton(_ r: AppModel.Resumable) -> some View {
        Button {
            Haptics.tap()
            Task { await app.resume() }
        } label: {
            HStack(spacing: 10) {
                Avatar(name: r.opponent, seat: 1, size: 32)
                Text(r.started ? "继续和 \(r.opponent) 的对局" : "回到房间 \(r.roomId)")
                    .font(.ui(15, .black))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .heavy))
            }
            .foregroundStyle(Theme.navy)
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(Capsule().fill(Color.white.opacity(0.94)))
        }
        .buttonStyle(.plain)
    }
}

/// 设置：声音、触感
struct SettingsSheet: View {
    @State private var haptics = Profile.haptics
    @State private var sound = Profile.sound

    var body: some View {
        NavigationStack {
            Form {
                Toggle("触感", isOn: $haptics).onChange(of: haptics) { _, v in Profile.haptics = v }
                Toggle("声音", isOn: $sound).onChange(of: sound) { _, v in Profile.sound = v }
                Section {
                    LabeledContent("对战服务", value: Config.api.host ?? "")
                    LabeledContent("战绩", value: "\(Profile.matchRecord.w) 胜 / \(Profile.matchRecord.g) 局")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
