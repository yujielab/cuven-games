// swift-tools-version:5.9
// 不依赖界面的那一层：联机协议（JSON 值、规范化 JSON + 校验值、增量补丁、房间码 / 粒子码编号）和牌桌几何（照网页端排版）。
// 单独成包：App 用它，`swift test` 拿网页端 / 服务器的 JS 实现生成的向量逐条核对（见 Tests/DealCoreTests/*.json）。
import PackageDescription

let package = Package(
    name: "DealCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "DealCore", targets: ["DealCore"])],
    targets: [
        .target(name: "DealCore"),
        .testTarget(name: "DealCoreTests", dependencies: ["DealCore"], resources: [.copy("vectors.json"), .copy("table-fixtures.json")]),
    ]
)
