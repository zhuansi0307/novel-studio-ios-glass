import XCTest

/// 发消息的端到端检查（演示模式，不连服务器）：输入文字、点发送，消息要出现在聊天里。
/// 分两种情况：键盘开着时点发送；收起键盘、输入框贴在屏幕最底下时点发送。
final class SendMessageTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchIdleChat() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoIdleChat"]
        app.launch()
        return app
    }

    private func field(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "composerField").firstMatch
    }

    func testSendWithKeyboardOpen() {
        let app = launchIdleChat()
        let input = field(app)
        XCTAssertTrue(input.waitForExistence(timeout: 180), "找不到输入框")
        input.tap()
        input.typeText("hello studio one")
        let send = app.buttons["sendButton"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "找不到发送按钮")
        XCTAssertTrue(send.isEnabled, "输入文字后发送按钮应该可用")
        send.tap()
        XCTAssertTrue(app.staticTexts["hello studio one"].waitForExistence(timeout: 5), "点发送后消息没有出现")
    }

    func testSendWithKeyboardDismissed() {
        let app = launchIdleChat()
        let input = field(app)
        XCTAssertTrue(input.waitForExistence(timeout: 180), "找不到输入框")
        input.tap()
        input.typeText("hello studio two")
        // 点聊天空白处收起键盘：输入框回到屏幕最底下（原来标签栏的位置）
        // 点聊天正文（不是按钮）收起键盘；不能点到顶部的模型标签，否则会弹出「模型与写手」面板
        app.staticTexts["去 AI 味完成，删掉了 12 处套话。"].tap()
        sleep(1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "点正文后键盘没有收起")
        XCTAssertFalse(app.navigationBars["模型与写手"].exists, "收键盘时误开了面板")
        let send = app.buttons["sendButton"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "找不到发送按钮")
        if !send.isHittable {
            // 打印界面层级，看右下角是什么挡住了发送按钮
            print("SEND_FRAME \(send.frame)")
            print("HIERARCHY_START")
            print(app.debugDescription)
            print("HIERARCHY_END")
        }
        XCTAssertTrue(send.isHittable, "发送按钮被挡住，点不到")
        send.tap()
        XCTAssertTrue(app.staticTexts["hello studio two"].waitForExistence(timeout: 5), "收起键盘后点发送，消息没有出现")
    }

    /// 键盘开着时，输入框上面不能有别的按钮挡着（键盘工具栏的玻璃按钮会浮在输入框上）。
    func testNothingCoversComposer() {
        let app = launchIdleChat()
        let input = field(app)
        XCTAssertTrue(input.waitForExistence(timeout: 180), "找不到输入框")
        input.tap()
        input.typeText("x")
        XCTAssertFalse(app.buttons["hideKeyboardButton"].exists, "键盘上方还有收起按钮")
        XCTAssertFalse(app.buttons["keyboardSendButton"].exists, "键盘上方还有发送按钮")
        XCTAssertTrue(app.buttons["sendButton"].isHittable, "发送按钮被挡住")
    }
}

/// 长聊天里往上翻，点右下角「回到最新」，要回到最后一条。
final class JumpToLatestTests: XCTestCase {
    func testJumpToLatest() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoLongChat"]
        app.launch()
        let last = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "第 60 条消息")).firstMatch
        let opened = last.waitForExistence(timeout: 60)
        if !opened {
            let shown = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "条消息")).allElementsBoundByIndex
                .prefix(12).map { String($0.label.prefix(8)) }
            print("VISIBLE_MESSAGES \(shown)")
        }
        XCTAssertTrue(opened, "打开时没有停在最后一条")
        for _ in 0..<6 { app.swipeDown() }
        sleep(1)
        XCTAssertFalse(last.exists && last.isHittable, "往上翻之后最后一条还在屏幕上，测试没翻上去")
        let jump = app.buttons["jumpToLatest"]
        XCTAssertTrue(jump.waitForExistence(timeout: 5), "往上翻后没有出现「回到最新」")
        jump.tap()
        sleep(2)
        let again = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "第 60 条消息")).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5) && again.isHittable, "点「回到最新」后没有回到最后一条")
    }
}
