import XCTest

final class AudioImportUITests: XCTestCase {
    func testImportEntryExplainsAppleExportAndCanBeCancelled() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        let entry = app.buttons["import-recording"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        entry.tap()
        XCTAssertTrue(app.staticTexts["Bring a call into Molterra."].waitForExistence(timeout: 10))
        let export = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Save Audio to Files")).firstMatch
        XCTAssertTrue(export.exists)
        let choose = app.buttons["choose-import-audio"]
        for _ in 0..<4 where !choose.isHittable { app.swipeUp() }
        XCTAssertTrue(choose.isHittable)
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = "Audio import instructions"; image.lifetime = .keepAlways; add(image)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
    }

    func testImportRequiresRightsAndAIConsentThenUsesExistingWorkspaceMeeting() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--import-preview", "--privacy-preview"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Call recording.wav"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.textFields["import-title"].exists)
        let image = XCTAttachment(screenshot: app.screenshot()); image.name = "Audio import review"; image.lifetime = .keepAlways; add(image)
        let confirm = app.buttons["confirm-audio-import"]
        for _ in 0..<5 where !confirm.isHittable { app.swipeUp() }
        XCTAssertFalse(confirm.isEnabled)
        let permission = app.switches["import-permission"]
        permission.tap()
        XCTAssertFalse(confirm.isEnabled, "Rights acknowledgement does not replace AI processing consent")
        app.buttons["Review AI processing"].tap()
        XCTAssertTrue(app.staticTexts["Before you import"].waitForExistence(timeout: 10))
        let allow = app.buttons["Allow AI processing"]
        for _ in 0..<5 where !allow.isHittable { app.swipeUp() }
        allow.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        XCTAssertTrue(app.buttons["import-recording"].waitForExistence(timeout: 10))
        let imported = app.staticTexts["Imported client call"]
        for _ in 0..<5 where !imported.isHittable { app.swipeUp() }
        XCTAssertTrue(imported.waitForExistence(timeout: 15))
        imported.tap()
        XCTAssertTrue(app.buttons["Open meeting note"].waitForExistence(timeout: 10))
    }

    func testFailedDiscardKeepsDraftVisibleAndAllowsRetry() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--import-preview", "--fail-first-import-discard"]
        app.launch()
        let draft = app.staticTexts["Call recording.wav"]
        XCTAssertTrue(draft.waitForExistence(timeout: 15))
        app.buttons["Cancel"].tap()
        let alert = app.alerts["Couldn’t remove the audio copy"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "tap Cancel again")).firstMatch.exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(draft.exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["import-recording"].waitForExistence(timeout: 10))
    }

    func testCancellingDraftDoesNotAddItToTheRecordingLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--import-preview"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Call recording.wav"].waitForExistence(timeout: 15))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["import-recording"].waitForExistence(timeout: 10))
        app.buttons["import-recording"].tap()
        XCTAssertTrue(app.staticTexts["Bring a call into Molterra."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Call recording.wav"].exists)
    }
}
