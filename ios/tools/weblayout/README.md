# 网页端排版核对工具

App 的牌桌是照网页端（`monopoly-deal.html`）一比一搬过来的：弧形地产区、对方那块的「花瓣」、中间一排、扇形手牌、主按钮的位置，
全部由 `DealCore` 里的 `TableLayout.swift` 算。这几个脚本保证它和网页端对得上：

```
网页端（浏览器里实际排出来的） ──probe.js / compare.js──▶ table-engine.js（JS 版，照网页端代码一行行搬的纯函数）
                                                           │ gen-fixtures.js
                                                           ▼
                         Core/Tests/DealCoreTests/table-fixtures.json ──swift test──▶ TableLayout.swift（Swift 版）
```

需要 Node 和 Playwright（`npm i -g playwright && npx playwright install chromium`；云端会话里已经装好）。
网页端在无头浏览器里打开，接口、WebSocket、卡图都在本机模拟，不连网；局面用 App 的演示局面（`MonopolyDeal/Resources/Demo/`）。

| 脚本 | 做什么 |
| --- | --- |
| `harness.js` | 打开网页端对局页的公共部分（模拟接口 / 卡图 / 安全区） |
| `probe.js <页面> <宽> <高> [上] [下]` | 量网页端的真实几何，写 `out/probe-*.json` 和截图 `out/web-*.png` |
| `compare.js out/probe-*.json` | 拿 JS 版引擎对网页端量到的几何（位置容差 1.5、角度 0.15°） |
| `gen-fixtures.js` | 用 JS 版引擎生成 Swift 版的核对用例（9 种屏幕 × 6 种桌面，共 63 例） |
| `interact.js <页面> <宽> <高> [上] [下]` | 网页端交互状态的截图：倍率弧、看牌面板、下拉面板 |
| `styledump.js <页面> <宽> <高> [上] [下]` | 抄下每种元素最后生效的样式（照搬样式时以它为准） |
| `table-engine.js` | JS 版排版引擎（`layoutTable`） |

## 网页端改了排版以后

1. 把改动照搬进 `table-engine.js`；
2. `node probe.js game 440 956 62 34` 等几个尺寸量一遍，`node compare.js out/probe-*.json` 对上（差几像素以内）；
3. `node gen-fixtures.js` 重新生成用例；
4. 把同样的改动搬进 `Core/Sources/DealCore/TableLayout.swift`，推上去让 CI 的 `swift test` 逐项核对。

## 已知的差别

- 网页端每次打开时排版迭代的次数不完全一样（要等卡图读到、按图校准牌的比例），同一屏幕前后两次量的结果会差几像素、
  圆环路径的数字会差一点；放不下滑着看的那几块，网页端会接着上一遍的滑动角度。比的时候看位置差在几像素以内就行
  （`SEED=1 node compare.js …` 按网页端实际滑到的角度比）。
- 没有安全区的 440×956（桌面浏览器）那种情况网页端的收敛结果本身不稳定，不用它核对；iPhone 都有安全区。
