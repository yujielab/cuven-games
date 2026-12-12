import Foundation

/// 部署相关的几个地址（和网页端 monopoly-deal.html 的 CONFIG 一致）
enum Config {
    /// 对战后端（Cloudflare Worker）
    static let api = URL(string: "https://monopoly.services.cuven.us")!
    static var socketBase: String { api.absoluteString.replacingOccurrences(of: "https://", with: "wss://") }
    /// 后端设了 ALLOWED_ORIGINS 时只认网页端的来源；原生 App 握手时带上同一个 Origin
    static let origin = "https://quantum.cuven.us"
    /// 卡图目录（R2）。App 里已经带了全部卡图，这里只在本地缺图时用
    static let cards = URL(string: "https://quantum.cuven.us/Tokio/games/")!
    /// 网页版的地址：分享邀请时附上「网页版#房间码」；不知道就只分享房间码
    static let webPage: String? = nil

    // 联机节奏（和网页端一样）
    static let pingInterval: TimeInterval = 15
    static let watchdog: TimeInterval = 6
    static let openTimeout: TimeInterval = 8
    static let actTimeout: TimeInterval = 15
}
