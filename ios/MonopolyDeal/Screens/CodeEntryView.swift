import SwiftUI
import DealCore

/// 输房间号（v12 Code）：六格、系统键盘；也能直接粘贴邀请链接；下面是最近进过的房间
struct CodeEntryView: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @FocusState private var focused: Bool

    private var code: String {
        String(text.uppercased().filter { RoomCode.alphabet.contains($0) }.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundIconButton(symbol: "xmark", label: "关闭") { app.error = nil; app.screen = .home }
                .padding(.top, 8)
            PageTitle(title: "输入房间号", subtitle: "6 位字母和数字 · 没有 0、O、1、I", alignment: .leading)
                .padding(.top, 20)
            ZStack {
                // 真正收字的输入框：看不见，六格跟着它显示
                TextField("", text: $text)
                    .focused($focused)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .submitLabel(.join)
                    .onSubmit(submit)
                    .opacity(0.02)
                    .accessibilityLabel("房间号")
                CodeTiles(code: code, cursor: focused && code.count < 6 ? code.count : nil)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            .frame(maxWidth: .infinity)
            .padding(.top, 28)
            .onChange(of: text) { _, new in
                // 粘贴整条邀请链接：认出里面的房间号
                if new.count > 6, let c = RoomCode.parse(new) { text = c }
                if code.count == 6 { Haptics.select() }
            }

            Button(action: submit) {
                HStack(spacing: 8) {
                    if app.working { ProgressView().tint(Theme.navy) }
                    Text(code.count < 6 ? "还差 \(6 - code.count) 位" : "加入房间")
                }
            }
            .buttonStyle(.chunky(.primary, height: 56))
            .disabled(code.count < 6 || app.working)
            .padding(.top, 24)

            if let e = app.error {
                Text(e).font(.ui(14, .heavy)).foregroundStyle(Theme.goldLight).padding(.top, 12)
            }

            let recent = Profile.seats.prefix(4)
            if !recent.isEmpty {
                Text("最近的房间").font(.ui(13, .heavy)).foregroundStyle(Theme.muted).padding(.top, 28)
                VStack(spacing: 8) {
                    ForEach(Array(recent), id: \.roomId) { s in
                        Button {
                            Task { await app.join(s.roomId) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.stack.fill").font(.system(size: 16, weight: .bold))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.roomId).font(.num(17))
                                    Text(s.at.formatted(.relative(presentation: .named))).font(.ui(12, .bold)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .heavy))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 58)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.1)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(FeltBackground())
        .onAppear { focused = true }
    }

    private func submit() {
        guard code.count == 6, !app.working else { return }
        Haptics.tap()
        Task { await app.join(code) }
    }
}
