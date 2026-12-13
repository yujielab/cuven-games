import SwiftUI
import UIKit

/// 一张牌（网页端 .card）：卡图按 2/3 的比例裁满，圆角 7.5%，没有描边，只靠柔和的投影和底色区分。
/// 双色多功能地产当成另一种颜色用时整张倒过来，和实体牌一样
struct CardView: View {
    /// nil = 背面
    let cardId: Int?
    var width: CGFloat
    /// 多功能地产现在当成哪种颜色（决定正放还是倒放）
    var asColor: String? = nil
    var shadow = true
    /// 圆角（默认牌宽的 7.5%；手牌张数里的小牌背是 2）
    var corner: CGFloat? = nil

    @Environment(\.displayScale) private var scale
    @State private var loaded: Loaded?

    private struct Loaded: Equatable {
        let key: String
        let image: UIImage
    }

    private var card: CardMeta? { cardId.flatMap { Meta.current.card($0) } }
    private var face: String { card?.face ?? "back" }
    private var height: CGFloat { width / Theme.cardRatio }
    private var bucket: CardImages.Bucket { .fitting(pointHeight: height, scale: scale) }
    private var key: String { "\(face)@\(bucket.rawValue)" }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner ?? width * 0.075, style: .circular)
        ZStack {
            if let img = CardImages.shared.cached(face, bucket) ?? (loaded?.key == key ? loaded?.image : nil) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: width, height: height)
                    .rotationEffect(CardArt.flipped(face: face, as: asColor) ? .degrees(180) : .zero)
            } else {
                CardPlaceholder(card: card, width: width)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .background(shape.fill(Theme.paper))
        .shadow(color: shadow ? Theme.ink.opacity(0.06) : .clear, radius: 1, y: 1)
        .shadow(color: shadow ? Theme.ink.opacity(0.07) : .clear, radius: 6, y: 4)
        .task(id: key) {
            guard CardImages.shared.cached(face, bucket) == nil else { return }
            if let img = await CardImages.shared.load(face, bucket) { loaded = Loaded(key: key, image: img) }
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let c = card else { return "牌背" }
        if c.isMoney { return "钱 \(money(c.value))" }
        if c.isProperty, let color = asColor ?? c.color { return "\(c.zh)，\(Meta.current.colorName(color))" }
        return c.zh
    }
}

/// 卡图还没解好（或者真的缺图）时的样子（网页端 .fb）：白底 + 色带 / 面值
struct CardPlaceholder: View {
    let card: CardMeta?
    let width: CGFloat

    var body: some View {
        let s = width / 80
        ZStack(alignment: .top) {
            if let c = card {
                Rectangle().fill(c.isMoney ? Color(hex: 0xf8f3e7) : c.isProperty ? Theme.paper : Color(hex: 0xeff1e9))
                if c.isProperty {
                    HStack(spacing: 0) {
                        ForEach(Array(c.propertyColors.prefix(2)), id: \.self) { k in Rectangle().fill(Theme.propertyColor(k)) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: width * 0.04))
                    .frame(height: width / Theme.cardRatio * 0.21)
                    .padding(.horizontal, width * 0.06)
                    .padding(.top, width / Theme.cardRatio * 0.05)
                    Text(c.isWild ? "多功能" : c.zh).font(.ui(11 * s, .bold)).foregroundStyle(Theme.ink).padding(.top, width * 0.6)
                } else if c.isMoney {
                    Text("\(c.value)M").font(.num(24 * s, .heavy)).foregroundStyle(Theme.goldDeep).frame(maxHeight: .infinity)
                } else {
                    Text(c.zh).font(.ui(11 * s, .semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                        .padding(width * 0.08).frame(maxHeight: .infinity)
                }
            } else {
                RadialGradient(colors: [Theme.wineHi, Theme.wine], center: UnitPoint(x: 0.3, y: 0.1), startRadius: 0, endRadius: width * 1.2)
                RoundedRectangle(cornerRadius: width * 0.05).strokeBorder(.white.opacity(0.9), lineWidth: max(1, width * 0.022)).padding(width * 0.07)
                Text("Deal").font(.system(size: width * 0.2, weight: .heavy)).italic().foregroundStyle(.white)
                    .rotationEffect(.degrees(-14)).frame(maxHeight: .infinity)
            }
        }
    }
}

/// 美术图（成就、老虎机、轮盘……）：App 里带的 Art/<名字>.webp
struct ArtImage: View {
    let name: String
    var size: CGFloat

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .task(id: name) {
            image = await CardImages.shared.load(name, .fitting(pointHeight: size, scale: scale), art: true)
        }
    }
}
