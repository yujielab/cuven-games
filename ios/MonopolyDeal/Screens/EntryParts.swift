import SwiftUI

/// 网页端的页面版式（.page）：白底，左右 20 的边距，元素间隔 12，最宽 520，能滚动
struct WebPage<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: spacing) { content() }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
    }
}

/// 首页顶上的三张牌（网页端 .hero）：两边各转 13°，中间那张高一点
struct Hero: View {
    var cardWidth: CGFloat = 104
    var height: CGFloat = 188

    var body: some View {
        let pick = { (face: String) in Meta.current.cards.first { $0.face == face }?.id }
        ZStack(alignment: .bottom) {
            if let a = pick("action-dealbreaker") {
                CardView(cardId: a, width: cardWidth).shadow(color: Theme.ink.opacity(0.14), radius: 20, y: 18)
                    .rotationEffect(.degrees(-13), anchor: UnitPoint(x: 0.5, y: 1.2)).offset(x: -38)
            }
            if let c = pick("money-10") {
                CardView(cardId: c, width: cardWidth).shadow(color: Theme.ink.opacity(0.14), radius: 20, y: 18)
                    .rotationEffect(.degrees(13), anchor: UnitPoint(x: 0.5, y: 1.2)).offset(x: 38)
            }
            if let b = pick("property-darkblue-2") {
                CardView(cardId: b, width: cardWidth).shadow(color: Theme.ink.opacity(0.14), radius: 20, y: 18)
                    .offset(y: -12)
            }
        }
        .padding(.bottom, 6)
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

struct H1: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 40, weight: .bold)).tracking(-1.2).multilineTextAlignment(.center).foregroundStyle(Theme.ink)
    }
}

struct H2: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 28, weight: .bold)).tracking(-0.5).multilineTextAlignment(.center).foregroundStyle(Theme.ink)
    }
}

/// 说明（网页端 .lede：17 灰，居中）
struct Lede: View {
    let text: String
    var body: some View {
        Text(text).font(.ui(17)).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 380)
    }
}

/// 房间号（网页端 .roomcode：等宽 30 粗、字距 .28em）
struct RoomCodeText: View {
    let code: String
    var body: some View {
        Text(code)
            .font(.system(size: 30, weight: .bold, design: .monospaced))
            .tracking(8.4)
            .foregroundStyle(Theme.ink)
            .padding(.leading, 8.4)
            .accessibilityLabel("房间号 \(code.map(String.init).joined(separator: " "))")
    }
}

/// 三个点依次跳（等待中）
struct WaitingDots: View {
    var color: Color = Theme.ink2

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    let p = (sin((t * 2 * .pi / 1.2) - Double(i) * 0.9) + 1) / 2
                    Circle().fill(color).frame(width: 6, height: 6).opacity(0.35 + 0.65 * p)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// 页面顶上的提示（会话的重连、出错）：曜石黑底香槟字，出错是酒红
struct SessionToast: View {
    let session: GameSession

    var body: some View {
        ZStack {
            if let n = session.notice {
                Text(n.text)
                    .font(.ui(14, .bold))
                    .foregroundStyle(n.kind == .error ? .white : Theme.goldHi)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(n.kind == .error ? AnyShapeStyle(Theme.wineGrad) : AnyShapeStyle(Theme.ink)))
                    .shadow(color: Theme.ink.opacity(0.12), radius: 8, y: 4)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { session.notice = nil }
                    .task(id: n.id) {
                        try? await Task.sleep(for: .seconds(2.8))
                        if session.notice?.id == n.id { session.notice = nil }
                    }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: session.notice?.id)
    }
}
