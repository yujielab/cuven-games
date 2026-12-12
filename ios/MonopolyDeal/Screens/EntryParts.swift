import SwiftUI

/// 「Monopoly Deal」字标：Fredoka 白字，藏青粗描边，下面再垫一层藏青（v12 的 LOGO）
struct Logo: View {
    var size: CGFloat = 44

    var body: some View {
        let t = Text("Monopoly Deal").font(.num(size))
        let w = max(2, size * 0.07)
        ZStack {
            outline(t, width: w).offset(y: size * 0.11)
            outline(t, width: w)
            t.foregroundStyle(.white)
        }
        .accessibilityElement()
        .accessibilityLabel("Monopoly Deal")
    }

    private func outline(_ t: Text, width: CGFloat) -> some View {
        ZStack {
            ForEach(0..<16, id: \.self) { i in
                let a = Double(i) / 16 * 2 * Double.pi
                t.foregroundStyle(Theme.navy).offset(x: cos(a) * width, y: sin(a) * width)
            }
        }
    }
}

/// 首页的一扇牌（几张代表牌，轻轻浮动）
struct HeroFan: View {
    var cardWidth: CGFloat = 92
    private let faces = ["rent-any", "property-red-1", "action-dealbreaker", "money-5", "wild-any"]

    var body: some View {
        let ids = faces.compactMap { f in Meta.current.cards.first { $0.face == f }?.id }
        ZStack {
            ForEach(Array(ids.enumerated()), id: \.offset) { i, id in
                let k = Double(i) - Double(ids.count - 1) / 2
                CardView(cardId: id, width: cardWidth)
                    .rotationEffect(.degrees(k * 9), anchor: .bottom)
                    .offset(x: k * cardWidth * 0.42, y: abs(k) * 6)
                    .zIndex(-abs(k))
            }
        }
        .frame(height: cardWidth * 1.75)
        .phaseAnimator([false, true]) { v, up in
            v.offset(y: up ? -6 : 6)
        } animation: { _ in .easeInOut(duration: 2) }
        .accessibilityHidden(true)
    }
}

/// 背后的一团柔光
struct Glow: View {
    var color: Color = .white.opacity(0.12)
    var size: CGFloat = 360

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [color, .clear], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 页面标题 + 一行说明
struct PageTitle: View {
    let title: String
    var subtitle: String?
    var size: CGFloat = 26
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 8) {
            Text(title).font(.ui(size, .black)).foregroundStyle(.white)
            if let subtitle {
                Text(subtitle).font(.ui(14, .bold)).foregroundStyle(Theme.muted)
            }
        }
        .multilineTextAlignment(alignment == .leading ? .leading : .center)
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
    }
}

/// 一排白色文字按钮（「扫粒子码 · 输房间号」）
struct TextLinks: View {
    let items: [(String, () -> Void)]

    var body: some View {
        HStack(spacing: 28) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Button(item.0, action: item.1)
                    .font(.ui(15, .heavy))
                    .foregroundStyle(.white)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
            }
        }
    }
}

/// 六格房间号（等人页显示、输入页编辑）
struct CodeTiles: View {
    let code: String
    var cursor: Int? = nil
    var tile: CGFloat = 46

    @State private var blink = false

    var body: some View {
        HStack(spacing: tile * 0.17) {
            ForEach(0..<6, id: \.self) { i in
                let chars = Array(code)
                let ch = i < chars.count ? String(chars[i]) : ""
                let filled = !ch.isEmpty
                let current = cursor == i
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(filled || current ? Theme.paper : Color.white.opacity(0.08))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(filled || current ? Theme.navy : Color.white.opacity(0.35), lineWidth: 2)
                    if filled {
                        Text(ch).font(.num(tile * 0.65)).foregroundStyle(Theme.navy)
                    } else if current {
                        Capsule().fill(Theme.navy).frame(width: 3, height: tile * 0.6).opacity(blink ? 0 : 1)
                    }
                }
                .frame(width: tile, height: tile * 1.26)
                .background {
                    if filled {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.navy).offset(y: 3)
                    } else if current {
                        RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.gold, lineWidth: 3).padding(-3)
                    }
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.5).repeatForever()) { blink = true }
        }
        .accessibilityElement()
        .accessibilityLabel(code.isEmpty ? "房间号，还没输入" : "房间号 \(code.map(String.init).joined(separator: " "))")
    }
}

/// 三个点依次跳（等待中）
struct WaitingDots: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let p = (sin((t * 2 * .pi / 1.2) - Double(i) * 0.9) + 1) / 2
                    Circle().fill(.white).frame(width: 7, height: 7).opacity(0.35 + 0.65 * p).offset(y: -3 * p)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
