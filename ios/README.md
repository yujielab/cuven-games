# Monopoly Deal · 原生 iOS App

SwiftUI + Metal 写的原生 App，不是网页套壳。规则全部在服务器（`monopoly-deal-worker.js`）里结算，App 和网页端用同一套联机协议 v2。

## 拿到安装包

推到 `main` 或 `claude/**` 分支、改动了 `ios/` 时，GitHub Actions（`.github/workflows/ios.yml`）会自动：

1. 跑 `DealCore` 的单元测试（规范化 JSON、校验值、增量补丁，和服务器 JS 实现生成的向量逐条核对）；
2. 用 Xcode 27 编 Release，打成未签名的 `MonopolyDeal-unsigned.ipa`，挂在那次运行的 Artifacts 里；
3. 在模拟器里用演示局面截图（最大的 iPhone、iPhone Duo、iPad mini），提交到 `refs/ci/ios-preview`：
   `git fetch origin refs/ci/ios-preview && git checkout FETCH_HEAD -- .`

装到手机上：用 AltStore / SideStore / Sideloadly（拿自己的 Apple ID 重签）或 TrollStore。

## 本机编译

```sh
brew install xcodegen
cd ios && xcodegen generate && open MonopolyDeal.xcodeproj
```

工程文件由 XcodeGen 现生成，不进仓库。需要 Xcode 27.1 以上（iPhone Duo 的系统行为要 iOS 27.1 SDK）。

演示模式（不连网，截图和调界面用）：启动参数 `-MDDemo <页面>`，页面有 `home`、`code`、`lobby`、`matching`、`fatal`、`game`、`respond`、`sayno`、`discard`、`over`。

## 目录

| 位置 | 内容 |
| --- | --- |
| `Core/` | `DealCore` 包：JSON 值、规范化 JSON + 校验值、增量补丁、房间码 / 粒子码编号，带单元测试 |
| `MonopolyDeal/Net/` | HTTP 接口（开房、加入、匹配、请 AI）、联机会话（WebSocket v2）、本机存的名字 / 座位 |
| `MonopolyDeal/Model/` | 服务器局面（view / options）和动作的模型 |
| `MonopolyDeal/Design/`、`Cards/` | v12 设计变量、按钮、卡图加载和缓存、牌的显示 |
| `MonopolyDeal/Screens/` | 首页、输房间号、扫粒子码、等人、匹配、出错 |
| `MonopolyDeal/Game/` | 牌桌（iPhone 一列，Duo 展开 / iPad 两栏）、出牌面板、回应、夜场玩法、结算 |
| `MonopolyDeal/Pairing/` | 粒子码（CPC）编码、显示、扫描，取自 `yujielab/cuven-pairing` |
| `MonopolyDeal/Resources/` | 网页端的卡图和美术图（webp）、Fredoka 字体（OFL）、规则数据 `meta.json`、演示局面 |

## 地址

`MonopolyDeal/App/Config.swift`：对战服务 `https://monopoly.services.cuven.us`；握手时带 `Origin: https://quantum.cuven.us`（后端设了 `ALLOWED_ORIGINS` 时要对得上）；卡图缺了从 `https://quantum.cuven.us/Tokio/games/` 取。
