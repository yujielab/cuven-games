import SwiftUI

/// v12「清爽版」的设计变量：绿色台呢、藏青描边、黄色主按钮、白色次按钮；数字用 Fredoka，中文用系统的苹方
enum Theme {
    // 台呢（对局、首页）
    static let feltTop = Color(hex: 0x41a183)
    static let feltMid = Color(hex: 0x2f8468)
    static let feltDeep = Color(hex: 0x246a53)
    // 夜场（赌场玩法：加注、轮盘、拍卖……）
    static let nightTop = Color(hex: 0x4b37a6)
    static let nightMid = Color(hex: 0x2a1f66)
    static let nightDeep = Color(hex: 0x150e37)

    static let navy = Color(hex: 0x1d2b53)
    static let ink = Color(hex: 0x17140f)
    static let paper = Color(hex: 0xfffdf8)
    static let gold = Color(hex: 0xffc93c)
    static let goldDeep = Color(hex: 0xffc22e)
    static let goldLight = Color(hex: 0xffd75e)
    static let mint = Color(hex: 0x1f9d5c)
    static let danger = Color(hex: 0xe2332b)
    /// 台呢上的次要文字
    static let muted = Color.white.opacity(0.72)
    /// 台呢上的浅底（chip、分组底）
    static let veil = Color.white.opacity(0.12)
    static let shade = Color(hex: 0x08281e).opacity(0.3)

    /// 牌的宽高比（卡图 720 × 1080）
    static let cardRatio: CGFloat = 2.0 / 3.0

    static func propertyColor(_ key: String?) -> Color {
        guard let hex = Meta.current.color(key)?.hex else { return .gray }
        return Color(hexString: hex)
    }

    /// 某个颜色底上用深字还是白字（和网页端 inkOn 一样按亮度算）
    static func ink(on key: String?) -> Color {
        guard let hex = Meta.current.color(key)?.hex else { return .white }
        return luminance(hexString: hex) > 0.4 ? ink : .white
    }

    static func luminance(hexString: String) -> Double {
        let n = Int(hexString.dropFirst(), radix: 16) ?? 0
        func lin(_ c: Int) -> Double {
            let v = Double(c) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(n >> 16) + 0.7152 * lin((n >> 8) & 255) + 0.0722 * lin(n & 255)
    }
}

// MARK: - 字体

extension Font {
    /// 数字、金额（Fredoka；没装上就退回系统圆体）
    static func num(_ size: CGFloat, bold: Bool = true) -> Font {
        .custom(bold ? "Fredoka-Bold" : "Fredoka-SemiBold", size: size, relativeTo: .body)
    }

    /// 界面文字：系统字（中文是苹方），圆体、偏粗，和卡通配色搭
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

// MARK: - 颜色

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: alpha)
    }

    /// "#RRGGBB"
    init(hexString: String) {
        self.init(hex: UInt32(hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888)
    }
}

// MARK: - 背景

/// 绿色台呢：上方亮、四周暗的径向渐变（D9：背景铺满整屏，包括 Duo 侧边那一列底下）
struct FeltBackground: View {
    var body: some View {
        GeometryReader { g in
            RadialGradient(stops: [
                .init(color: Theme.feltTop, location: 0),
                .init(color: Theme.feltMid, location: 0.52),
                .init(color: Theme.feltDeep, location: 1),
            ], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: max(g.size.width * 1.3, g.size.height * 0.75))
        }
        .ignoresSafeArea()
    }
}

/// 夜场：紫色的赌场灯光
struct NightBackground: View {
    var body: some View {
        GeometryReader { g in
            RadialGradient(stops: [
                .init(color: Theme.nightTop, location: 0),
                .init(color: Theme.nightMid, location: 0.46),
                .init(color: Theme.nightDeep, location: 1),
            ], center: UnitPoint(x: 0.5, y: 0), startRadius: 0, endRadius: max(g.size.width * 1.2, g.size.height * 0.6))
        }
        .ignoresSafeArea()
    }
}
