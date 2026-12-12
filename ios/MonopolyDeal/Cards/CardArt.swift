import SwiftUI
import UIKit
import ImageIO

/// 牌面 → 卡图。App 里带了网页端的全部卡图（Resources/Cards/<牌面>.webp，720 × 1080）和美术图（Resources/Art/<名字>.webp）；
/// 万一缺了哪张，就按网页端 CONFIG.FILES 的文件名从 R2 取（走 Cloudflare 缩图），存进本机缓存。
enum CardArt {
    /// 双色多功能地产：图里正着朝上的是哪种颜色。被当作另一种颜色时卡倒过来显示（和实体牌一样）
    static let upright: [String: String] = [
        "wild-darkblue-green": "darkBlue", "wild-green-railroad": "railroad", "wild-lightblue-railroad": "lightBlue",
        "wild-railroad-utility": "railroad", "wild-lightblue-brown": "lightBlue", "wild-pink-orange": "pink", "wild-red-yellow": "yellow",
    ]

    /// R2 上的文件名（不含 .png），和网页端 CONFIG.FILES 一致
    static let remoteFiles: [String: String] = [
        "money-1": "1", "money-2": "2", "money-3": "3", "money-4": "4", "money-5": "5", "money-10": "10",
        "property-brown-1": "棕色+成都", "property-brown-2": "棕色+武汉",
        "property-lightblue-1": "浅蓝色+大连", "property-lightblue-2": "浅蓝色+哈尔滨", "property-lightblue-3": "浅蓝色+沈阳",
        "property-pink-1": "玫红色+济南", "property-pink-2": "玫红色+南昌", "property-pink-3": "玫红色+青岛",
        "property-orange-1": "橙色+贵阳", "property-orange-2": "橙色+厦门", "property-orange-3": "橙色+长沙",
        "property-red-1": "红色+杭州", "property-red-2": "红色+南京", "property-red-3": "红色+苏州",
        "property-yellow-1": "黄色+兰州", "property-yellow-2": "黄色+西安", "property-yellow-3": "黄色+郑州",
        "property-green-1": "绿色+福州", "property-green-2": "绿色+广州", "property-green-3": "绿色+天津",
        "property-darkblue-1": "蓝色+北京", "property-darkblue-2": "蓝色+上海",
        "property-railroad-1": "黑色+北京站", "property-railroad-2": "黑色+重庆站", "property-railroad-3": "黑色+广州站", "property-railroad-4": "黑色+上海站",
        "property-utility-1": "灰绿色+电力公司", "property-utility-2": "灰绿色+自来水公司",
        "wild-darkblue-green": "深蓝色+亮绿色+多功能地产", "wild-green-railroad": "黑色+亮绿色+多功能地产",
        "wild-lightblue-railroad": "浅蓝色+黑色+多功能地产", "wild-railroad-utility": "黑色+浅绿色+多功能地产",
        "wild-lightblue-brown": "浅蓝色+褐色+多功能地产", "wild-pink-orange": "粉色+橙色+多功能地产", "wild-red-yellow": "黄色+红色+多功能地产",
        "wild-any": "全色通用+多功能地产",
        "action-dealbreaker": "交易破坏者", "action-justsayno": "反对行动", "action-slydeal": "狡猾交易", "action-forceddeal": "强买强卖",
        "action-debtcollector": "讨债人", "action-birthday": "今天是你的生日", "action-passgo": "经过", "action-doublerent": "租金翻倍",
        "action-house": "房屋", "action-hotel": "旅馆",
        "rent-darkblue-green": "租金_深蓝色+绿色", "rent-red-yellow": "租金_红色+黄色", "rent-pink-orange": "租金_紫红色+橙色",
        "rent-lightblue-brown": "租金_棕色+浅蓝色", "rent-railroad-utility": "租金_薄荷绿+黑色", "rent-any": "租金_任意颜色",
        "action-bankruptcy": "破产", "action-liquidation": "清算", "action-hugewin": "Huge_Win",
        "back": "背面",
    ]

    /// 这张牌当成 color 用时要不要倒过来
    static func flipped(face: String, as color: String?) -> Bool {
        guard let color, let up = upright[face] else { return false }
        return up != color
    }

    static func bundleURL(face: String) -> URL? {
        Bundle.main.url(forResource: face, withExtension: "webp", subdirectory: "Cards")
    }

    static func artURL(_ key: String) -> URL? {
        Bundle.main.url(forResource: key, withExtension: "webp", subdirectory: "Art")
    }

    static func remoteURL(face: String, width: Int = 720) -> URL? {
        guard let file = remoteFiles[face],
              let enc = (file + ".png").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        let path = Config.cards.path.hasSuffix("/") ? Config.cards.path : Config.cards.path + "/"
        return URL(string: "https://\(Config.cards.host ?? "quantum.cuven.us")/cdn-cgi/image/width=\(width),format=auto,quality=90,fit=scale-down\(path)\(enc)")
    }
}

/// 解码好的卡图缓存。按显示大小分三档（像素高 300 / 540 / 1080），同一张图在一个档里只解一次
final class CardImages: @unchecked Sendable {
    static let shared = CardImages()

    enum Bucket: Int, CaseIterable {
        case small = 300, medium = 540, large = 1080

        static func fitting(pointHeight: CGFloat, scale: CGFloat) -> Bucket {
            let px = pointHeight * scale
            return allCases.first { CGFloat($0.rawValue) >= px * 0.9 } ?? .large
        }
    }

    private let cache = NSCache<NSString, UIImage>()
    private let queue = DispatchQueue(label: "md.cards", qos: .userInitiated, attributes: .concurrent)
    private let diskDir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("cards", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private init() {
        cache.countLimit = 260
    }

    private func key(_ name: String, _ b: Bucket) -> NSString { "\(name)@\(b.rawValue)" as NSString }

    /// 已经解好的（不等）
    func cached(_ name: String, _ b: Bucket) -> UIImage? {
        cache.object(forKey: key(name, b))
    }

    /// 解一张（在后台线程上）：先找 App 里带的，再找本机缓存，最后从 R2 下载
    func load(_ name: String, _ b: Bucket, art: Bool = false) async -> UIImage? {
        if let img = cached(name, b) { return img }
        let local = art ? CardArt.artURL(name) : CardArt.bundleURL(face: name)
        let disk = diskDir.appendingPathComponent(name + ".img")
        let url: URL? = local ?? (FileManager.default.fileExists(atPath: disk.path) ? disk : nil)
        if let url {
            let img = await decode(url, maxPixel: b.rawValue)
            if let img { cache.setObject(img, forKey: key(name, b)) }
            return img
        }
        guard !art, let remote = CardArt.remoteURL(face: name) else { return nil }
        guard let (data, resp) = try? await URLSession.shared.data(from: remote),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? data.write(to: disk, options: .atomic)
        let img = await decode(disk, maxPixel: b.rawValue)
        if let img { cache.setObject(img, forKey: key(name, b)) }
        return img
    }

    /// 启动时把桌面上常用的小图先解好，第一次发牌时不卡
    func prewarm() {
        let faces = Set(Meta.current.cards.map(\.face)).union(["back"])
        for f in faces {
            Task.detached(priority: .utility) { _ = await self.load(f, .small) }
        }
    }

    private func decode(_ url: URL, maxPixel: Int) async -> UIImage? {
        await withCheckedContinuation { cont in
            queue.async {
                let opts = [kCGImageSourceShouldCache: false] as CFDictionary
                guard let src = CGImageSourceCreateWithURL(url as CFURL, opts) else { cont.resume(returning: nil); return }
                let thumb: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                ]
                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumb as CFDictionary) else { cont.resume(returning: nil); return }
                cont.resume(returning: UIImage(cgImage: cg))
            }
        }
    }
}
