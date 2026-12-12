import SwiftUI
import UIKit

// MARK: - 按钮（网页端 .btn：52 高的胶囊，按下缩一点）

struct WebButtonStyle: ButtonStyle {
    enum Kind { case primary, plain, gold, alert }
    var kind: Kind = .primary
    var height: CGFloat = 52
    var fontSize: CGFloat = 17
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.ui(fontSize, .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(foreground)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Capsule().fill(fill(pressed)))
            .contentShape(Capsule())
            .scaleEffect(pressed ? 0.97 : 1)
            .opacity(enabled ? 1 : 0.4)
            .animation(.easeOut(duration: 0.16), value: pressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary, .alert: return .white
        case .plain, .gold: return Theme.ink
        }
    }

    private func fill(_ pressed: Bool) -> AnyShapeStyle {
        switch kind {
        case .primary: return AnyShapeStyle(pressed ? Theme.wineDown : Theme.wine)
        case .alert: return AnyShapeStyle(Theme.wineGrad)
        case .plain: return AnyShapeStyle(pressed ? Theme.mist2 : Theme.mist)
        case .gold: return AnyShapeStyle(Theme.goldFace)
        }
    }
}

extension ButtonStyle where Self == WebButtonStyle {
    static var wine: WebButtonStyle { WebButtonStyle(kind: .primary) }
    static var mist: WebButtonStyle { WebButtonStyle(kind: .plain) }
    static var gold: WebButtonStyle { WebButtonStyle(kind: .gold) }
    static var alert: WebButtonStyle { WebButtonStyle(kind: .alert) }
    static func web(_ kind: WebButtonStyle.Kind, height: CGFloat = 52, fontSize: CGFloat = 17) -> WebButtonStyle {
        WebButtonStyle(kind: kind, height: height, fontSize: fontSize)
    }
}

/// 下划线文字按钮（网页端 .link：金色下划线）
struct LinkButton: View {
    let title: String
    var color: Color = Theme.ink
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.ui(16))
                .foregroundStyle(color)
                .underline(true, color: Theme.gold)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}

/// 圆形浅灰按钮（网页端 .dock .round）
struct RoundButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.mist))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - 输入框、分段（网页端 .field、.seg）

struct FieldLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.ui(13)).foregroundStyle(Theme.ink2).padding(.leading, 4).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WebTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.ui(17))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.mist))
    }
}

struct Segmented: View {
    let options: [(String, String)]
    @Binding var value: String

    var body: some View {
        GeometryReader { g in
            let w = (g.size.width - 6) / CGFloat(max(options.count, 1))
            let idx = options.firstIndex { $0.0 == value } ?? 0
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.mist)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Theme.paper)
                    .shadow(color: Theme.ink.opacity(0.1), radius: 4, y: 3)
                    .frame(width: w, height: 44)
                    .offset(x: 3 + CGFloat(idx) * w)
                    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: idx)
                HStack(spacing: 0) {
                    ForEach(options, id: \.0) { opt in
                        Button {
                            Haptics.select()
                            value = opt.0
                        } label: {
                            Text(opt.1)
                                .font(.ui(15, .semibold))
                                .foregroundStyle(value == opt.0 ? Theme.ink : Theme.ink2)
                                .frame(width: w, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(value == opt.0 ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 3)
            }
        }
        .frame(height: 50)
    }
}

// MARK: - 小部件

/// 手牌张数：一张小牌背 + ×N（网页端 .hc）
struct HandCountChip: View {
    let count: Int
    var over = false

    var body: some View {
        HStack(spacing: 5) {
            CardView(cardId: nil, width: 16, shadow: false)
                .shadow(color: Theme.ink.opacity(0.18), radius: 1.5, x: -1)
            Text("×\(count)")
                .font(.num(13, .semibold))
                .foregroundStyle(over ? .white : Theme.ink2)
                .padding(.horizontal, over ? 6 : 0)
                .background(Capsule().fill(over ? Theme.wine : .clear))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Theme.paper).shadow(color: Theme.ink.opacity(0.08), radius: 4, y: 2))
        .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.08), lineWidth: 1))
        .accessibilityElement()
        .accessibilityLabel("手牌 \(count) 张")
    }
}

/// 赢需要几套：一格一套，凑齐的那格涂成那套的颜色（网页端 .slots）
struct SetSlots: View {
    let full: [String]
    let need: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(need, 1), id: \.self) { k in
                Capsule()
                    .fill(k < full.count ? Theme.propertyColor(full[k]) : Theme.mist2)
                    .frame(width: 22, height: 10)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("已凑齐 \(min(full.count, need)) / \(need) 套")
    }
}

/// 转圈
struct Spinner: View {
    var color: Color = Theme.ink2
    @State private var spin = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.75)
            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .frame(width: 14, height: 14)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .onAppear { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = true } }
            .accessibilityHidden(true)
    }
}

/// 页面上的出错提示（网页端 .note：酒红底白字）
struct NoteLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.ui(14))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.wine))
    }
}

// MARK: - 触感

@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let notify = UINotificationFeedbackGenerator()
    private static let pick = UISelectionFeedbackGenerator()

    static func tap() { guard Profile.haptics else { return }; light.impactOccurred() }
    static func thump() { guard Profile.haptics else { return }; medium.impactOccurred() }
    static func select() { guard Profile.haptics else { return }; pick.selectionChanged() }
    static func success() { guard Profile.haptics else { return }; notify.notificationOccurred(.success) }
    static func warning() { guard Profile.haptics else { return }; notify.notificationOccurred(.warning) }
    static func error() { guard Profile.haptics else { return }; notify.notificationOccurred(.error) }
}
