import XCTest

final class ConsumerFlowTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchArguments = ["--offline-study", "--skip-onboarding"]
        app.launch()
    }

    private func tap(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), name)
        if !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func openOffer() {
        tap("Find offers")
        tap("Try a sample offer")
        tap("Connect sample source")
        tap("Review offer")
        XCTAssertTrue(app.staticTexts["Sharing terms"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Approve category"].isEnabled)
    }

    func testApprovalAndRemoval() {
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
        capture("01 Services")
        openOffer()
        tap("Groceries")
        XCTAssertTrue(app.buttons["Groceries"].wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["Approve category"].isEnabled)
        capture("02 Terms")
        tap("Approve category")
        XCTAssertTrue(app.staticTexts["Category approved"].waitForExistence(timeout: 5))
        capture("03 Receipt")
        tap("Done")
        app.tabBars.buttons["Privacy"].tap()
        tap("Remove category")
        tap("Remove")
        XCTAssertTrue(app.staticTexts["None"].waitForExistence(timeout: 5))
        capture("04 Privacy")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["$0.25"].waitForExistence(timeout: 5))
    }

    func testDisconnectAndReset() {
        tap("Link a source")
        tap("Connect sample source")
        app.tabBars.buttons["Services"].tap()
        tap("Your source")
        tap("Disconnect source")
        app.tabBars.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts["Offer withdrawn"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Privacy"].tap()
        tap("Reset demo")
        tap("Reset")
        XCTAssertTrue(app.buttons["Link a source"].waitForExistence(timeout: 5))
    }

    func testDeclineNeedsNoCategory() {
        openOffer()
        tap("Decline offer")
        XCTAssertTrue(app.staticTexts["Offer declined"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["$0.00"].exists)
    }
}
