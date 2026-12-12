import SwiftUI
import UIKit

/// 一张牌：网页端的卡图，圆角裁好，外面一圈藏青描边（v12：牌都是平放的，不歪）。
/// 双色多功能地产当成另一种颜色用时整张倒过来，和实体牌一样
struct CardView: View {
    /// nil = 背面
    let cardId: Int?
    var width: CGFloat
    /// 多功能地产现在当成哪种颜色（决定正放还是倒放）
    var asColor: String? = nil
    var shadow = true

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
        let r = width * 0.075
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        ZStack {
            if let img = CardImages.shared.cached(face, bucket) ?? (loaded?.key == key ? loaded?.image : nil) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .rotationEffect(CardArt.flipped(face: face, as: asColor) ? .degrees(180) : .zero)
            } else {
                CardPlaceholder(card: card, width: width)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.navy, lineWidth: max(1.5, width * 0.025)))
        .shadow(color: shadow ? Theme.shade : .clear, radius: width * 0.05, y: width * 0.04)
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

/// 卡图还没解好（或者真的缺图）时的样子：白底 + 色带 / 面值，看得出是哪张
struct CardPlaceholder: View {
    let card: CardMeta?
    let width: CGFloat

    var body: some View {
        let s = width / 88
        ZStack(alignment: .top) {
            Rectangle().fill(card == nil ? Theme.feltTop : Theme.paper)
            if let c = card {
                if c.isProperty {
                    let colors = c.propertyColors.prefix(2)
                    HStack(spacing: 0) {
                        ForEach(Array(colors), id: \.self) { k in Rectangle().fill(Theme.propertyColor(k)) }
                    }
                    .frame(height: 30 * s)
                    Text(c.isWild ? "多功能" : c.zh)
                        .font(.ui(11 * s, .heavy))
                        .foregroundStyle(Theme.ink(on: c.propertyColors.first))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .frame(height: 30 * s)
                        .padding(.horizontal, 4 * s)
                } else if c.isMoney {
                    Text(money(c.value)).font(.num(26 * s)).foregroundStyle(Theme.navy).frame(maxHeight: .infinity)
                } else {
                    VStack(spacing: 6 * s) {
                        Text(c.zh).font(.ui(12 * s, .heavy)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.5)
                        Text(money(c.value)).font(.num(13 * s)).foregroundStyle(Theme.navy.opacity(0.7))
                    }
                    .foregroundStyle(Theme.navy)
                    .padding(6 * s)
                    .frame(maxHeight: .infinity)
                }
            } else {
                Text("DEAL").font(.num(22 * s)).foregroundStyle(.white).frame(maxHeight: .infinity)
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
