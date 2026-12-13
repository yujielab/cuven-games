import XCTest

/// 用演示局面（启动参数 -MDDemo <页面>，不连网）把主要页面走一遍并截图，附在测试结果里（CI 导出后提交到 refs/ci/ios-preview）。
/// 截图名以 md- 开头；在 iPad 上跑时就是宽屏（Duo 展开）的版面
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-MDDemo", page, "-MDTest"]
        app.launch()
        // 卡图在后台解码：等一会儿再拍
        Thread.sleep(forTimeInterval: 2.5)
        return app
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        print("SNAP \(name)")
    }

    private func first(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    /// 手牌里名字以 prefix 开头的那张（手牌带 hand-<牌号> 的标识，不会点到桌上的同名牌）
    private func handCard(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'hand-' AND label BEGINSWITH %@", prefix)).firstMatch
    }

    func testEntryPages() {
        for page in ["home", "lobby", "matching", "fatal"] {
            let app = launch(page)
            snap(app, "md-\(page)")
            app.terminate()
        }
    }

    func testGamePages() {
        for page in ["game", "respond", "sayno", "discard", "over"] {
            let app = launch(page)
            snap(app, "md-\(page)")
            app.terminate()
        }
    }

    /// 横过来：iPad 上就是宽屏两栏（Duo 展开横拿）的版面；iPhone 只支持竖屏，转了也不变
    func testLandscape() {
        let app = launch("game")
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 1.5)
        snap(app, "md-game-landscape")
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
    }

    func testGameInteractions() {
        let app = launch("game")
        // 点租金卡：主按钮那里弹出倍率弧（×1–×5、存进银行、取消）
        let rent = handCard(app, "租金")
        if rent.waitForExistence(timeout: 3) {
            rent.tap()
            Thread.sleep(forTimeInterval: 1)
            snap(app, "md-game-card-rent")
            let cancel = app.buttons["取消"]
            if cancel.exists { cancel.tap() } else { rent.tap() }
            Thread.sleep(forTimeInterval: 0.6)
        } else {
            print("SNAP 没找到租金卡")
        }
        // 多功能地产：看牌面板（两种颜色）
        let wild = handCard(app, "多功能地产")
        if wild.waitForExistence(timeout: 2) {
            wild.tap()
            Thread.sleep(forTimeInterval: 1)
            snap(app, "md-game-card-wild")
            // 看牌面板要打开：标题就是牌名
            let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '多功能地产'")).firstMatch
            print(title.exists ? "SNAP 看牌面板打开了" : "SNAP 看牌面板没打开")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            Thread.sleep(forTimeInterval: 0.6)
        }
        // 顶部信息条：下拉面板（菜单、表情、发消息）
        let bar = app.buttons["topbar"]
        if bar.waitForExistence(timeout: 2) {
            bar.tap()
            Thread.sleep(forTimeInterval: 1)
            snap(app, "md-game-drawer")
            let more = app.buttons["更多设置"]
            if more.exists {
                more.tap()
                Thread.sleep(forTimeInterval: 1)
                snap(app, "md-game-menu")
            }
        }
        app.terminate()
    }
}
