# Monopoly Deal · 原生 iOS App

SwiftUI + Metal 写的原生 App，不是网页套壳。规则全部在服务器（`monopoly-deal-worker.js`）里结算，App 和网页端用同一套联机协议 v2。
对局页照网页端（`monopoly-deal.html`）一比一复刻：牌桌的位置全部由 `DealCore` 的 `TableLayout` 算（照网页端的排版代码一行行搬过来，
和网页端逐项核对过，见 `tools/weblayout/`），样式按网页端最后生效的值画。开发经过和还没做的见 [`DEVLOG.md`](DEVLOG.md)。

## 拿到安装包

推到 `main` 或 `claude/**` 分支、改动了 `ios/` 时，GitHub Actions（`.github/workflows/ios.yml`）会自动：

1. 跑 `DealCore` 的单元测试（规范化 JSON、校验值、增量补丁和服务器 JS 实现生成的向量逐条核对；牌桌几何和网页端排版的 JS 版逐项核对）；
2. 用 Xcode 27 编 Release，打成未签名的 `MonopolyDeal-unsigned.ipa`，挂在那次运行的 Artifacts 里，另外提交到 `refs/ci/ios-ipa`：
   `git fetch origin refs/ci/ios-ipa && git checkout FETCH_HEAD -- MonopolyDeal-unsigned.ipa`
3. 在模拟器里用演示局面截图（最大的 iPhone、iPhone Duo、iPad mini），连同崩溃报告提交到 `refs/ci/ios-preview`：
   `git fetch origin refs/ci/ios-preview && git checkout FETCH_HEAD -- .`

装到手机上：用 AltStore / SideStore / Sideloadly（拿自己的 Apple ID 重签）或 TrollStore。

## 本机编译

```sh
brew install xcodegen
cd ios && xcodegen generate && open MonopolyDeal.xcodeproj
```

工程文件由 XcodeGen 现生成，不进仓库。需要 Xcode 27.1 以上（iPhone Duo 的系统行为要 iOS 27.1 SDK）。

演示模式（不连网，截图和调界面用）：启动参数 `-MDDemo <页面>`，页面有 `home`、`lobby`、`matching`、`fatal`、`game`、`respond`、`sayno`、`discard`、`over`。
再加 `-MDTest`（截图测试用）不放一直循环的动画。

## 目录

| 位置 | 内容 |
| --- | --- |
| `Core/` | `DealCore` 包：JSON 值、规范化 JSON + 校验值、增量补丁、房间码 / 粒子码编号、牌桌排版（`TableLayout`），带单元测试 |
| `MonopolyDeal/Net/` | HTTP 接口（开房、加入、匹配、请 AI）、联机会话（WebSocket v2）、本机存的名字 / 座位 |
| `MonopolyDeal/Model/` | 服务器局面（view / options）和动作的模型 |
| `MonopolyDeal/Design/`、`Cards/` | 网页端的颜色和按钮、音效合成、卡图加载和缓存、牌的显示 |
| `MonopolyDeal/Screens/` | 首页（含输房间码）、扫粒子码、房间建好了、匹配、出错 |
| `MonopolyDeal/Game/` | 牌桌（iPhone 一列，Duo 展开 / 横屏宽屏两栏）、倍率弧、在桌上选目标、拖牌、下拉面板和菜单、看牌 / 出牌面板、回应、夜场玩法、特效、结束页 |
| `MonopolyDeal/Pairing/` | 粒子码（CPC）编码、显示、扫描，取自 `yujielab/cuven-pairing` |
| `MonopolyDeal/Resources/` | 网页端的卡图和美术图（webp）、规则数据 `meta.json`、演示局面 |
| `tools/weblayout/` | 网页端排版核对工具：在浏览器里量网页端、JS 版排版引擎、给 Swift 版生成核对用例 |

## 地址

`MonopolyDeal/App/Config.swift`：对战服务 `https://monopoly.services.cuven.us`；握手时带 `Origin: https://quantum.cuven.us`（后端设了 `ALLOWED_ORIGINS` 时要对得上）；卡图缺了从 `https://quantum.cuven.us/Tokio/games/` 取。
