import XCTest

final class ConsumerOnboardingTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shot = 0

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launch()
    }

    private func tap(_ name: String) {
        let named = NSPredicate(format: "label == %@ OR identifier == %@ OR label BEGINSWITH %@", name, name, name + ",")
        let button = app.buttons.matching(named).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), name)
        // The pinned action bar covers the bottom of the page.
        let page = app.scrollViews.firstMatch
        for _ in 0..<8 where !button.isHittable || (page.exists && button.frame.maxY > page.frame.maxY - 150 && button.frame.minY > page.frame.midY) {
            let from = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
            from.press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        button.tap()
    }

    private func type(_ text: String, into name: String) {
        let field = app.textFields[name].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), name)
        field.tap()
        field.typeText(text)
    }

    private func see(_ text: String) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 5), text)
    }

    /// Full-screen capture, so a system prompt drawn over the app is included.
    private func capture(_ name: String) {
        shot += 1
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = String(format: "%02d %@", shot, name)
        image.lifetime = .keepAlways
        add(image)
    }

    /// The simulator remembers an earlier answer, in which case iPhone shows no prompt.
    private func answerPrompt(_ choice: String, named name: String) {
        let button = springboard.buttons[choice].firstMatch
        if button.waitForExistence(timeout: 5) {
            capture(name)
            button.tap()
        }
    }

    private func signUp(apple: Bool = false, year: String = "1990") {
        see("Get paid for the data you choose to share")
        tap("Get started")
        if apple {
            tap("Sign in with Apple, demo")
        } else {
            type("pat@example.com", into: "Email")
            tap("Continue with email")
            type("246810", into: "6-digit code")
            tap("Verify code")
        }
        type("Pat", into: "First name")
        type("Lee", into: "Last name")
        tap("Continue")
        type("04", into: "Month")
        type("23", into: "Day")
        type(year, into: "Year")
        tap("Continue")
    }

    private func home() {
        type("MO", into: "State")
        type("63130", into: "ZIP code")
        tap("Continue")
    }

    private func finishWithEverythingOff() {
        see("Turn on location")
        tap("Not now")
        see("Turn on notifications")
        tap("Not now")
        see("0 of 6 areas on")
        tap("Continue")
        see("Privacy choices")
        tap("Continue")
        see("Review your answers")
    }

    func testFullPath() {
        see("Get paid for the data you choose to share")
        capture("Welcome")
        tap("Browse a sample offer")
        see("Sharing terms")
        capture("Sample offer")
        tap("Done")
        tap("Get started")

        see("Create your account")
        tap("Terms")
        see("Terms")
        tap("Done")
        tap("Privacy Policy")
        see("Privacy policy")
        tap("Done")
        tap("Continue with email")
        see("Enter a valid email address.")
        type("pat@example.com", into: "Email")
        capture("Create account")
        tap("Continue with email")

        see("Enter your code")
        tap("Back")
        see("Create your account")
        tap("Continue with email")
        type("246810", into: "6-digit code")
        capture("Email code")
        tap("Verify code")

        type("Pat", into: "First name")
        type("Lee", into: "Last name")
        capture("Legal name")
        tap("Continue")

        type("02", into: "Month")
        type("30", into: "Day")
        type("1990", into: "Year")
        tap("Continue")
        see("Enter a real date, for example 04 / 23 / 1990.")
        app.textFields["Day"].tap()
        app.textFields["Day"].typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "23")
        capture("Date of birth")
        tap("Continue")

        type("MO", into: "State")
        type("63130", into: "ZIP code")
        capture("Home state and ZIP")
        tap("Continue")

        see("Turn on location")
        capture("Location explanation")
        tap("Continue")
        answerPrompt("Allow While Using App", named: "Location system prompt")

        see("Turn on notifications")
        capture("Notifications explanation")
        tap("Continue")
        answerPrompt("Allow", named: "Notifications system prompt")

        see("0 of 6 areas on")
        capture("Your data picture, all off")
        tap("purchases")
        see("Collected")
        capture("Life area consent")
        app.swipeUp()
        capture("Life area consent, reward and actions")
        tap("Turn on Purchases and receipts")
        tap("Create a receipt forwarding address")
        tap("purchases")
        tap("assistants")
        tap("Turn on AI assistants")
        tap("Claude")
        tap("Use Molterra AI chat")
        capture("AI assistants")
        tap("assistants")
        tap("places")
        tap("Not now")
        see("2 of 6 areas on")
        app.swipeDown()
        capture("Your data picture, two on")
        tap("Continue")

        see("Privacy choices")
        for name in ["Join the reward program", "Use my precise location", "Share app analytics"] {
            XCTAssertFalse(app.buttons[name].isSelected, name)
        }
        tap("Join the reward program")
        XCTAssertTrue(app.buttons["Join the reward program"].wait(for: \.isSelected, toEqual: true, timeout: 5))
        capture("Privacy choices")
        tap("Continue")

        see("Review your answers")
        see("Email (demo) · pat@example.com")
        see("Pat Lee")
        see("02/23/1990 · 18 or over")
        see("Missouri 63130")
        capture("Review receipt")
        app.swipeUp()
        see("On · Create a receipt forwarding address")
        see("On · Use Molterra AI chat")
        see("Claude")
        capture("Review receipt, choices")
        app.swipeUp()
        see("Joined · $0.25 simulated USD per accepted offer")
        capture("Review receipt, consents")
        tap("Finish")

        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
        capture("Existing app")
    }

    func testUnderEighteenStopsAndKeepsNothing() {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date()) - 17
        signUp(year: String(year))
        see("You’re not eligible right now")
        see("We have not kept your date of birth or any other answer you gave.")
        capture("Under 18 stop")
        XCTAssertFalse(app.buttons["Back"].exists)
        XCTAssertFalse(app.buttons["Continue"].exists)
        XCTAssertEqual(app.textFields.count, 0)
    }

    func testSkippingPermissionsAndEveryAreaOffStillFinishes() {
        signUp(apple: true)
        home()
        finishWithEverythingOff()
        see("Apple (demo)")
        see("Skipped · Typed ZIP used")
        app.swipeUp()
        see("Skipped · Offers wait in the inbox")
        see("0 of 6 areas on")
        app.swipeUp()
        see("Not joined")
        tap("Finish")
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
        tap("Find offers")
        tap("Try a sample offer")
        tap("Connect sample source")
        tap("Review offer")
        see("Sharing terms")
    }

    func testAccountDeletionReturnsToWelcome() {
        signUp(apple: true)
        home()
        finishWithEverythingOff()
        tap("Finish")
        app.tabBars.buttons["Privacy"].tap()
        tap("Sign-up receipt")
        see("Pat Lee")
        tap("Done")
        tap("Delete my account and answers")
        tap("Delete")
        see("Get paid for the data you choose to share")
        tap("Get started")
        tap("Sign in with Apple, demo")
        XCTAssertEqual(app.textFields["First name"].value as? String, "")
    }
}
