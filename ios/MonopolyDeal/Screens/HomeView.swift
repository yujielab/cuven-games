import SwiftUI
import DealCore

/// 首页（网页端 homeHTML）：三张牌、标题、说明、继续上一局、名字、规则（平衡 / 官方）、全球匹配、创建房间；
/// 下面是输房间码加入（也能粘贴邀请链接），App 多一个「扫粒子码」
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var code = ""
    @State private var codeError: String?
    @FocusState private var focus: Field?

    enum Field { case name, code }

    var body: some View {
        @Bindable var app = app
        WebPage {
            Hero()
            H1(text: "Monopoly Deal")
            Lede(text: "两个人，一副牌。匹配全球玩家，或建房间邀请朋友。")
            if let r = app.resumable { resume(r) }
            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    FieldLabel(text: "你的名字")
                    TextField("对方会看到这个名字", text: $app.name)
                        .textFieldStyle(WebTextFieldStyle())
                        .focused($focus, equals: .name)
                        .submitLabel(.done)
                }
                Segmented(options: [("balanced", "平衡规则"), ("official", "官方规则")], value: $app.preset)
                Text(app.preset == "balanced" ? "先手第一回合不摸牌，抵消先手优势。" : "和实体卡牌一样：先手第一回合也摸 2 张。")
                    .font(.ui(13))
                    .foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 4)
                Button {
                    focus = nil
                    Task { await app.quickMatch() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "globe").font(.system(size: 17, weight: .semibold))
                        Text("与全球玩家匹配")
                    }
                }
                .buttonStyle(.gold)
                Button("创建房间") {
                    focus = nil
                    Task { await app.createRoom() }
                }
                .buttonStyle(.wine)
                if let e = app.error { NoteLabel(text: e) }
            }
            .disabled(app.working)
            .opacity(app.working ? 0.6 : 1)
            VStack(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(spacing: 6) {
                        FieldLabel(text: "收到了房间码？")
                        TextField("6 位房间码，或粘贴邀请链接", text: $code)
                            .textFieldStyle(WebTextFieldStyle())
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .code)
                            .submitLabel(.join)
                            .onSubmit(joinCode)
                    }
                    Button("加入", action: joinCode)
                        .buttonStyle(.mist)
                        .frame(width: 84)
                }
                if let e = codeError { NoteLabel(text: e) }
                Button {
                    focus = nil
                    app.error = nil
                    app.screen = .scan
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "viewfinder").font(.system(size: 17, weight: .semibold))
                        Text("扫对方的粒子码加入")
                    }
                }
                .buttonStyle(.mist)
            }
            .padding(.top, 8)
        }
        .onTapGesture { focus = nil }
    }

    private func resume(_ r: AppModel.Resumable) -> some View {
        Button {
            Task { await app.resume() }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.started ? "继续和 \(r.opponent) 的对局" : "回到上一个房间").font(.ui(17, .semibold))
                    Text("房间 \(r.roomId)").font(.ui(13)).foregroundStyle(Theme.ink2)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink3)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .frame(minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.mist))
        }
        .buttonStyle(.plain)
    }

    private func joinCode() {
        focus = nil
        guard let c = RoomCode.parse(code) else {
            codeError = code.isEmpty ? "先输入房间码" : "房间码是 6 位字母和数字（没有 0、O、1、I）"
            return
        }
        codeError = nil
        Task {
            if !(await app.join(c)) { codeError = app.error; app.error = nil }
        }
    }
}
