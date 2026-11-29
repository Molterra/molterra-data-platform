import XCTest

final class AccountTransitionTests: XCTestCase {
    func testRestoringAnAccountClosesAnotherWorkspacesActiveRecording() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-preview", "--other-recording-workspace"]
        app.launch()
        let record = app.buttons["record-conversation"]
        XCTAssertTrue(record.waitForExistence(timeout: 15))
        XCTAssertTrue(record.isEnabled)
        XCTAssertTrue(record.label.contains("Record a conversation"))
        XCTAssertFalse(app.buttons["Pause"].exists)
        XCTAssertFalse(app.staticTexts["Figma · Onsite pilot"].exists)
    }

    func testPendingLogoutBlocksAccountDeletionAndDuplicateLogout() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--hold-logout"]
        app.launch()
        let account = app.buttons["Account"]
        XCTAssertTrue(account.waitForExistence(timeout: 15))
        account.tap()
        let signOut = app.buttons["Sign out"]
        for _ in 0..<4 where !signOut.isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["Delete account"].isEnabled)
        signOut.tap()

        let pending = app.buttons["Signing out…"]
        XCTAssertTrue(pending.waitForExistence(timeout: 10))
        XCTAssertFalse(pending.isEnabled)
        XCTAssertFalse(app.buttons["Delete account"].isEnabled)
        XCTAssertFalse(app.buttons["Done"].isEnabled)
    }
}
