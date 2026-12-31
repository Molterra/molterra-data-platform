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

    func testAutomaticRemindersRequireNoStoreSelection() {
        app.terminate()
        app.resetAuthorizationStatus(for: .location)
        app.launch()
        tap("Connect")
        tap("connect-nearby")
        XCTAssertTrue(app.staticTexts["Receipt reminders"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields.firstMatch.exists)
        XCTAssertFalse(app.buttons["Chipotle"].exists)
        if app.buttons["disableVisits"].exists { tap("disableVisits") }
        capture("One opt-in")
        tap("enableVisits")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "Allow While Using App", "Change to Always Allow"] {
            let button = springboard.buttons[label].firstMatch
            if button.waitForExistence(timeout: 3) { button.tap() }
        }
        XCTAssertTrue(app.staticTexts["Automatic reminders on"].waitForExistence(timeout: 6))
        capture("Monitoring active")
        XCTAssertTrue(app.buttons["disableVisits"].exists)
        tap("disableVisits")
        XCTAssertTrue(app.buttons["enableVisits"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["disableVisits"].exists)
    }

    func testNearbyPreviewOffersReceiptAndNeedsApproval() {
        tap("Connect")
        tap("connect-nearby")
        XCTAssertTrue(app.staticTexts["Receipt reminders"].waitForExistence(timeout: 5))
        capture("Receipt reminders")
        tap("demoNearby")
        XCTAssertTrue(app.buttons["Choose a screenshot or photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["selectTopic"].label.contains("Dining"))
        XCTAssertFalse(app.buttons["shareDecision"].exists)
        capture("A receipt after lunch")
        tap("Review $0.25 offer")
        XCTAssertTrue(app.staticTexts["Share this category?"].waitForExistence(timeout: 5))
        capture("Consent before credit")
        tap("Not now")
        XCTAssertTrue(app.staticTexts["Receipt reminders"].waitForExistence(timeout: 5))
    }

    func testServicesHeaderShowsWordmarkWithoutDemoBadge() {
        XCTAssertTrue(app.staticTexts["Services"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Molterra"].exists)
        XCTAssertFalse(app.staticTexts["Demo"].exists)
        let home = app.scrollViews.firstMatch
        let offers = home.buttons["Find offers"]
        XCTAssertTrue(offers.isHittable)
        XCTAssertLessThan(offers.frame.maxY, home.buttons["addDecision"].frame.minY)
        for name in ["Connect", "assistantHub", "offerAlerts"] {
            XCTAssertTrue(home.buttons[name].isHittable, name)
        }
        let alerts = home.buttons["offerAlerts"]
        XCTAssertEqual(alerts.label, "Offer alerts")
        XCTAssertTrue(["Purchase alerts on", "Purchase alerts off"].contains(alerts.value as? String ?? ""))
        for name in ["History", "Privacy"] {
            XCTAssertFalse(home.buttons[name].exists)
            XCTAssertTrue(app.tabBars.buttons[name].isHittable)
        }
        XCTAssertFalse(home.buttons["Your sources"].exists)
        tap("Study terms")
        XCTAssertTrue(app.staticTexts["Sharing terms"].waitForExistence(timeout: 5))
    }

    func testLargeTextHomeOpensInbox() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 8))
        capture("Services, large text")
        tap("Find offers")
        XCTAssertTrue(app.buttons["purchaseInbox"].waitForExistence(timeout: 5))
    }

    func testQuickConnections() {
        tap("Connect")
        XCTAssertTrue(app.staticTexts["Connections"].waitForExistence(timeout: 5))
        capture("Connections")
        tap("connect-store")
        tap("Try a sample checkout")
        tap("quick-Groceries")
        XCTAssertTrue(app.staticTexts["Share this category?"].waitForExistence(timeout: 5))
        tap("Not now")
        tap("Done")
        tap("connect-files")
        XCTAssertTrue(app.buttons["Choose receipt folder"].waitForExistence(timeout: 5))
        tap("Done")
        tap("connect-assistant")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ChatGPT Check-In'")).firstMatch.waitForExistence(timeout: 5))
        capture("Prebuilt action")
        tap("Done")
        tap("connect-shortcut")
        tap("guide-wallet")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Wallet Tap'")).firstMatch.waitForExistence(timeout: 5))
        capture("Wallet preset")
    }

    func testAIQuestionNeedsConfirmationWithoutNotificationPermission() {
        tap("assistantHub")
        XCTAssertTrue(app.staticTexts["AI check-ins"].waitForExistence(timeout: 5))
        capture("AI sources")
        tap("guide-ChatGPT")
        XCTAssertTrue(app.staticTexts["After using ChatGPT"].waitForExistence(timeout: 5))
        tap("guide-Gemini")
        XCTAssertTrue(app.staticTexts["After using Gemini"].waitForExistence(timeout: 5))
        capture("AI automation")
        tap("checkInNow")
        XCTAssertTrue(app.staticTexts["Did AI help you shop?"].waitForExistence(timeout: 5))
        let review = app.buttons["Review category"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertTrue(review.wait(for: \.isEnabled, toEqual: false, timeout: 5))
        capture("AI review")
        tap("Count my question only")
        XCTAssertTrue(app.staticTexts["1 question confirmed"].waitForExistence(timeout: 5))
        capture("Private count")
        tap("Clear count")
        XCTAssertTrue(app.staticTexts["1 question confirmed"].waitForNonExistence(timeout: 5))
        tap("Done")
        app.tabBars.buttons["Inbox"].tap()
        tap("questionInbox")
        tap("Transport")
        tap("Review category")
        XCTAssertTrue(app.staticTexts["Share Transport?"].waitForExistence(timeout: 5))
        capture("AI category terms")
        tap("Not now")
        app.tabBars.buttons["Services"].tap()
        tap("assistantHub")
        XCTAssertTrue(app.staticTexts["AI check-ins"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["1 question confirmed"].exists)
    }

    func testHotelResearchToPurchase() {
        tap("addDecision")
        capture("Add a step")
        tap("tryHotel")
        tap("Save privately")
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 5))
        tap("Done")
        tap("addDecision")
        tap("tryHotel")
        XCTAssertTrue(app.buttons["linkResearch"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["linkResearch"].isSelected)
        tap("linkResearch")
        capture("Link the earlier search")
        tap("Review $0.25 offer")
        XCTAssertTrue(app.staticTexts["Share this category?"].waitForExistence(timeout: 5))
        capture("Category review")
        tap("shareDecision")
        XCTAssertTrue(app.staticTexts["$0.25 credited"].waitForExistence(timeout: 5))
        tap("Done")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Hotels"].waitForExistence(timeout: 5))
        capture("Hotel history")
        tap("Clear")
        tap("Clear history")
        XCTAssertTrue(app.staticTexts["Hotels"].waitForNonExistence(timeout: 5))
    }

    func testRuleToHotelLinkWithoutReadingMessages() {
        tap("assistantHub")
        tap("guide-ChatGPT")
        let notification = app.segmentedControls.buttons["Notification"]
        if !notification.isSelected { notification.tap() }
        capture("ChatGPT notification rule")
        tap("reviewAssistant")
        XCTAssertTrue(app.staticTexts["What did you explore?"].waitForExistence(timeout: 5))
        tap("quick-Hotels")
        capture("Confirm the assistant")
        tap("Save privately")
        XCTAssertTrue(app.staticTexts["Saved privately"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Reported by you'")).firstMatch.exists)
        tap("Done")
        tap("Done")
        tap("offerAlerts")
        tap("appNotificationRules")
        capture("App notifications")
        tap("guide-hotelAlert")
        XCTAssertTrue(app.staticTexts["Hotel booking"].waitForExistence(timeout: 5))
        capture("Hotel alert rule")
        tap("reviewRule")
        XCTAssertTrue(app.buttons["linkResearch"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["linkResearch"].isSelected)
        tap("linkResearch")
        capture("Confirm the link")
        tap("Review $0.25 offer")
        XCTAssertTrue(app.staticTexts["Share this category?"].waitForExistence(timeout: 5))
        tap("Not now")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        tap("Done")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Hotels"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["$0.25 credited"].exists)
    }

    func testScreenshotRuleNeedsASelection() {
        tap("offerAlerts")
        tap("guide-screenshot")
        tap("reviewRule")
        XCTAssertTrue(app.buttons["Choose a screenshot or photo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["shareDecision"].exists)
        capture("Screenshot selection")
    }

    func testPurchaseReminderReviewWithoutNotificationsOrUpload() {
        tap("offerAlerts")
        XCTAssertTrue(app.buttons["guide-message"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["guide-wallet"].exists)
        XCTAssertTrue(app.buttons["guide-shoppingApp"].exists)
        XCTAssertTrue(app.buttons["guide-receiptEmail"].exists)
        capture("Alert setup")
        tap("Done")
        app.tabBars.buttons["Inbox"].tap()
        tap("purchaseInbox")
        XCTAssertTrue(app.buttons["quick-Groceries"].waitForExistence(timeout: 5))
        capture("Purchase check-in")
        tap("quick-Groceries")
        XCTAssertTrue(app.staticTexts["Share this category?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shareDecision"].exists)
        tap("Not now")
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["$0.00"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Groceries"].exists)
    }

    func testReceiptSources() {
        tap("Connect")
        tap("connect-files")
        let choose = app.buttons["Choose receipt folder"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertTrue(choose.isEnabled)
        capture("Receipt sources")
        tap("Done")
        XCTAssertTrue(choose.waitForNonExistence(timeout: 5))
        tap("rides")
        XCTAssertTrue(app.staticTexts["Rides & travel"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Choose receipt folder"].exists)
        XCTAssertTrue(app.buttons["scanReceipt"].exists)
        capture("Ride connection")
        tap("Uber")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5))
        tap("Send message")
        XCTAssertTrue(app.buttons["Transport"].wait(for: \.isSelected, toEqual: true, timeout: 5))
        tap("Review category")
        XCTAssertTrue(app.staticTexts["Share Transport?"].waitForExistence(timeout: 5))
        capture("Transport review")
        tap("Not now")
        XCTAssertTrue(app.buttons["rides"].waitForExistence(timeout: 5))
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
        tap("sampleCheckout")
        tap("Connect sample source")
        app.tabBars.buttons["Services"].tap()
        let ticket = app.buttons["Find offers"]
        XCTAssertTrue(ticket.waitForExistence(timeout: 5))
        XCTAssertEqual(ticket.value as? String, "1 sample offer to review")
        capture("Pending sample")
        tap("sampleCheckout")
        tap("Disconnect source")
        XCTAssertTrue(app.buttons["Disconnect source"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(ticket.value as? String, "You choose what to share.")
        app.tabBars.buttons["Inbox"].tap()
        XCTAssertTrue(app.staticTexts["Offer withdrawn"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Privacy"].tap()
        tap("Reset demo")
        tap("Reset")
        XCTAssertTrue(app.buttons["sampleCheckout"].waitForExistence(timeout: 5))
    }

    func testDeclineNeedsNoCategory() {
        openOffer()
        tap("Decline offer")
        XCTAssertTrue(app.staticTexts["Offer declined"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["$0.00"].exists)
    }
}
