import Foundation

// 粒子码（CPC）的编码、显示、扫描原样取自 yujielab/cuven-pairing 的 ios/Cuven/Pairing（7798cde）：
//   PairCodec.swift、PairNet.swift、PairCloud.swift、PairScanner.swift、PairShaders.metal，
//   资源 cpc1-spec.json、cpc1.json、cpc1.bin、pair-density.png 在 Resources/Pairing。
// 那边的登录流程（PairService / PairViews）不搬：这里粒子码只装房间号（见 DealCore 的 RoomPairCode）。
// 那几个文件引用的 App 内符号，在这里补上。

/// Cuven 主 App 的演示模式开关（演示时不画粒子云）。这里一直画
enum DemoData {
    static var enabled: Bool { false }
}
