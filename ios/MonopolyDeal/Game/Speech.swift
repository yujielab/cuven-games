import SwiftUI

/// 名字旁边的对话气泡（表情、聊天）
struct SpeechBubble: View {
    let session: GameSession
    let seat: Int
    @State private var shown: GameSession.Bubble?

    var body: some View {
        ZStack {
            if let b = shown {
                Text(b.text)
                    .font(b.text.count <= 2 ? .system(size: 26) : .ui(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.paper))
                    .shadow(color: Theme.ink.opacity(0.14), radius: 10, y: 4)
                    .fixedSize()
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: shown?.id)
        .onChange(of: session.bubble?.id) { _, _ in
            guard let b = session.bubble, b.seat == seat else { return }
            shown = b
            SoundFX.shared.play("pop")
            Task {
                try? await Task.sleep(for: .seconds(2.6))
                if shown?.id == b.id { shown = nil }
            }
        }
        .allowsHitTesting(false)
    }
}
