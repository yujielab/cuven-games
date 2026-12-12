import SwiftUI
import UIKit

// MARK: - 按钮

/// v12 的厚按钮：2 点藏青描边，下面垫一块 5 点高的藏青「底座」，按下去时整块沉下去
struct ChunkyButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, danger, special }
    var kind: Kind = .primary
    var height: CGFloat = 54
    var expand = true
    var radius: CGFloat = 18
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        let solid = kind != .ghost && enabled
        let depth: CGFloat = solid ? 5 : 0
        ZStack {
            if solid {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.navy)
                    .offset(y: depth)
            }
            configuration.label
                .font(.ui(height >= 50 ? 17 : 15, .heavy))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 16)
                .frame(maxWidth: expand ? .infinity : nil, minHeight: height)
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
                .overlay {
                    if solid {
                        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.navy, lineWidth: 2)
                    } else if kind == .ghost {
                        RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(enabled ? 0.55 : 0.25), lineWidth: 2)
                    }
                }
                .offset(y: pressed ? depth - 1 : 0)
        }
        .padding(.bottom, depth)
        .contentShape(Rectangle())
        .animation(.spring(response: 0.18, dampingFraction: 0.7), value: pressed)
    }

    private var fill: AnyShapeStyle {
        guard enabled else { return AnyShapeStyle(Color.white.opacity(0.16)) }
        switch kind {
        case .primary: return AnyShapeStyle(LinearGradient(colors: [Theme.goldLight, Theme.goldDeep], startPoint: .top, endPoint: .bottom))
        case .secondary: return AnyShapeStyle(Theme.paper)
        case .ghost: return AnyShapeStyle(Color.white.opacity(0.08))
        case .danger: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xff7a6e), Color(hex: 0xe2483d)], startPoint: .top, endPoint: .bottom))
        case .special: return AnyShapeStyle(LinearGradient(colors: [Color(hex: 0xa78bfa), Color(hex: 0x8b5cf6)], startPoint: .top, endPoint: .bottom))
        }
    }

    private var foreground: Color {
        guard enabled else { return .white.opacity(0.55) }
        switch kind {
        case .primary, .secondary: return Theme.navy
        case .ghost, .danger, .special: return .white
        }
    }
}

extension ButtonStyle where Self == ChunkyButtonStyle {
    static var primary: ChunkyButtonStyle { ChunkyButtonStyle(kind: .primary) }
    static var secondary: ChunkyButtonStyle { ChunkyButtonStyle(kind: .secondary) }
    static var ghost: ChunkyButtonStyle { ChunkyButtonStyle(kind: .ghost) }
    static func chunky(_ kind: ChunkyButtonStyle.Kind, height: CGFloat = 54, expand: Bool = true) -> ChunkyButtonStyle {
        ChunkyButtonStyle(kind: kind, height: height, expand: expand)
    }
}

/// 台呢上的圆形图标钮（聊天、菜单、关闭）
struct RoundIconButton: View {
    let symbol: String
    var size: CGFloat = 40
    var label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.veil))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - 小部件

/// 浅底小胶囊：「手牌 5」「银行 $8M」
struct Chip: View {
    let text: String
    var icon: String?
    var tint: Color = Theme.veil
    var foreground: Color = .white

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
            Text(text).font(.ui(12, .heavy))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule().fill(tint))
    }
}

/// 还能出几张：亮着的是剩下的次数
struct PlayPips: View {
    let left: Int
    let max: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<Swift.max(max, 0), id: \.self) { i in
                Circle()
                    .fill(i < left ? Theme.gold : Color.white.opacity(0.22))
                    .overlay(Circle().strokeBorder(i < left ? Theme.navy : .clear, lineWidth: 1.5))
                    .frame(width: 11, height: 11)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("还能出 \(left) 张")
    }
}

/// 头像：名字的第一个字，底色按座位
struct Avatar: View {
    let name: String
    var seat: Int
    var size: CGFloat = 36
    var online = true

    var body: some View {
        Text(String(name.prefix(1)))
            .font(.ui(size * 0.46, .heavy))
            .foregroundStyle(Theme.navy)
            .frame(width: size, height: size)
            .background(Circle().fill(seat == 0 ? Theme.goldLight : Color(hex: 0xa7dbf2)))
            .overlay(Circle().strokeBorder(Theme.navy, lineWidth: 2))
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(online ? Theme.mint : Color.gray)
                    .frame(width: size * 0.3, height: size * 0.3)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
            }
    }
}

/// 页面顶部的提示条（出错、重连、超时）
struct NoticeBanner: View {
    let notice: GameSession.Notice

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 14, weight: .bold))
            Text(notice.text).font(.ui(14, .heavy)).multilineTextAlignment(.leading)
        }
        .foregroundStyle(notice.kind == .error ? .white : Theme.navy)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Capsule().fill(background))
        .overlay(Capsule().strokeBorder(Theme.navy, lineWidth: 2))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }

    private var icon: String {
        switch notice.kind {
        case .info: return "info.circle.fill"
        case .ok: return "checkmark.circle.fill"
        case .warn: return "clock.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var background: Color {
        switch notice.kind {
        case .info: return Theme.paper
        case .ok: return Color(hex: 0xc9f2d6)
        case .warn: return Theme.goldLight
        case .error: return Theme.danger
        }
    }
}

// MARK: - 触感

@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notify = UINotificationFeedbackGenerator()
    private static let pick = UISelectionFeedbackGenerator()

    static func tap() { guard Profile.haptics else { return }; light.impactOccurred() }
    static func thump() { guard Profile.haptics else { return }; medium.impactOccurred() }
    static func snap() { guard Profile.haptics else { return }; rigid.impactOccurred(intensity: 0.8) }
    static func select() { guard Profile.haptics else { return }; pick.selectionChanged() }
    static func success() { guard Profile.haptics else { return }; notify.notificationOccurred(.success) }
    static func warning() { guard Profile.haptics else { return }; notify.notificationOccurred(.warning) }
    static func error() { guard Profile.haptics else { return }; notify.notificationOccurred(.error) }
}
