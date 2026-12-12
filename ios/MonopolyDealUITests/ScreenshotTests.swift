import XCTest

/// 用演示局面（启动参数 -MDDemo <页面>，不连网）把主要页面走一遍并截图，附在测试结果里（CI 导出后提交到 refs/ci/ios-preview）。
/// 截图名以 md- 开头；在 iPad 上跑时就是宽屏（Duo 展开）的版面
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(_ page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-MDDemo", page]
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

    func testEntryPages() {
        for page in ["home", "code", "lobby", "matching", "fatal"] {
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
        // 点一张租金卡：选中抬起，操作条变成「收租」
        let rent = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '租金'")).firstMatch
        if rent.waitForExistence(timeout: 3) {
            rent.tap()
            Thread.sleep(forTimeInterval: 0.8)
            snap(app, "md-game-selected")
            let collect = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '收租'")).firstMatch
            if collect.waitForExistence(timeout: 2) {
                collect.tap()
                Thread.sleep(forTimeInterval: 0.8)
                snap(app, "md-game-rent-panel")
                app.buttons["取消"].firstMatch.tap()
                Thread.sleep(forTimeInterval: 0.5)
            }
        } else {
            print("SNAP 没找到租金卡")
        }
        // 多功能地产：选颜色
        let wild = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH '多功能地产'")).firstMatch
        if wild.waitForExistence(timeout: 2) {
            wild.tap()
            Thread.sleep(forTimeInterval: 0.6)
            let place = app.buttons["放到地产"].firstMatch
            if place.waitForExistence(timeout: 2) {
                place.tap()
                Thread.sleep(forTimeInterval: 0.8)
                snap(app, "md-game-property-panel")
            }
        }
        app.terminate()
        // 菜单
        let app2 = launch("game")
        let menu = app2.buttons["菜单"].firstMatch
        if menu.waitForExistence(timeout: 3) {
            menu.tap()
            Thread.sleep(forTimeInterval: 0.8)
            snap(app2, "md-game-menu")
        }
        app2.terminate()
    }
}
