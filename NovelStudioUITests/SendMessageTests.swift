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
        XCTAssertTrue(input.waitForExistence(timeout: 15), "找不到输入框")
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
        XCTAssertTrue(input.waitForExistence(timeout: 15), "找不到输入框")
        input.tap()
        input.typeText("hello studio two")
        // 收起键盘：输入框回到屏幕最底下（原来标签栏的位置）
        let hide = app.buttons["hideKeyboardButton"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5), "键盘上方没有收起按钮")
        hide.tap()
        sleep(1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "键盘没有收起")
        let send = app.buttons["sendButton"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "找不到发送按钮")
        XCTAssertTrue(send.isHittable, "发送按钮被挡住，点不到")
        send.tap()
        XCTAssertTrue(app.staticTexts["hello studio two"].waitForExistence(timeout: 5), "收起键盘后点发送，消息没有出现")
    }

    func testKeyboardToolbarSend() {
        let app = launchIdleChat()
        let input = field(app)
        XCTAssertTrue(input.waitForExistence(timeout: 15), "找不到输入框")
        input.tap()
        input.typeText("hello studio three")
        let send = app.buttons["keyboardSendButton"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "键盘上方没有发送按钮")
        send.tap()
        XCTAssertTrue(app.staticTexts["hello studio three"].waitForExistence(timeout: 5), "键盘上方的发送没有发出消息")
    }
}
