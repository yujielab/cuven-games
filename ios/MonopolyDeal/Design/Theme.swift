import SwiftUI

/// 和网页端（monopoly-deal.html 的 :root）同一套颜色：纯白底、曜石黑字，重点色勃艮第酒红（主按钮、对方、警示）
/// 和香槟金（钱、倍率、出牌次数、高亮），祖母绿只做点缀。字用系统字（中文是苹方）
enum Theme {
    static let ink = Color(hex: 0x17140f)       // 曜石黑
    static let ink2 = Color(hex: 0x6f6d6a)      // 小字
    static let ink3 = Color(hex: 0xaeadab)
    static let paper = Color.white
    static let mist = Color(hex: 0xf6f6f6)
    static let mist2 = Color(hex: 0xe8e8e7)
    static let wine = Color(hex: 0x7d1431)
    static let wineHi = Color(hex: 0xa51d43)
    static let wineDown = Color(hex: 0x5e0d24)
    static let gold = Color(hex: 0xc49a3a)
    static let goldHi = Color(hex: 0xecd28e)
    static let goldDeep = Color(hex: 0x8a6a22)
    /// 弧线（虚线）的颜色：自己这边金色，对方那边灰
    static let goldLine = Color(hex: 0xe3c477)
    static let emerald = Color(hex: 0x0f5c46)

    /// 牌的宽高比（网页端 --ratio：读到卡图后按图校准，卡图是 720×1080，即 2/3）
    static let cardRatio: CGFloat = 2.0 / 3.0

    static var wineGrad: LinearGradient {
        LinearGradient(stops: [.init(color: wineHi, location: 0), .init(color: wine, location: 0.58), .init(color: wineDown, location: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var goldGrad: LinearGradient {
        LinearGradient(stops: [.init(color: Color(hex: 0xe3c477), location: 0), .init(color: gold, location: 0.55), .init(color: goldDeep, location: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 金底上要写字时用的浅香槟金（配曜石黑字）
    static var goldFace: LinearGradient {
        LinearGradient(stops: [.init(color: goldHi, location: 0), .init(color: Color(hex: 0xd8b867), location: 0.45), .init(color: gold, location: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// color-mix(in srgb, 颜色 amount, 白)：成套说明的淡色底
    static func mix(_ key: String?, _ amount: Double) -> Color {
        guard let hex = Meta.current.color(key)?.hex, let n = Int(hex.dropFirst(), radix: 16) else { return mist }
        func ch(_ c: Int) -> Double { (Double(c) * amount + 255 * (1 - amount)) / 255 }
        return Color(.sRGB, red: ch(n >> 16), green: ch((n >> 8) & 255), blue: ch(n & 255), opacity: 1)
    }

    static func propertyColor(_ key: String?) -> Color {
        guard let hex = Meta.current.color(key)?.hex else { return .gray }
        return Color(hexString: hex)
    }

    /// 某个颜色底上用黑字还是白字（和网页端 inkOn 一样按亮度算）
    static func textOn(_ key: String?) -> Color {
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

extension Font {
    /// 界面文字：系统字（中文是苹方），和网页端一样
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// 数字：等宽数字
    static func num(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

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
