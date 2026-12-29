import XCTest

final class ConsumerOnboardingTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shot = 0

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app.launchArguments = ["--offline-study", "--still"]
    }

    private func reveal(_ element: XCUIElement, in page: XCUIElement) {
        // Drag in the page margin: a drag that starts on a control can toggle it.
        let edge: CGFloat = 0.02
        func drag(from start: CGFloat, to end: CGFloat) -> Bool {
            let before = element.frame
            page.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: start))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: end)))
            return element.frame != before
        }
        // A floating tab bar can overlap a row even when XCTest reports it as hittable.
        let tabs = app.tabBars.firstMatch
        let bottom = tabs.exists ? tabs.frame.minY : CGFloat.infinity
        // At accessibility sizes the review can span more than eight short drags.
        // Keep scrolling while the target is moving, then tap its visible center.
        for _ in 0..<24 {
            let frame = element.frame, bounds = page.frame
            if element.isHittable && bounds.contains(frame) && frame.maxY <= bottom { break }
            let above = frame.minY < bounds.minY
            if !drag(from: above ? 0.4 : 0.6, to: above ? 0.7 : 0.3) { break }
        }
    }

    private func tap(_ name: String) {
        let named = NSPredicate(format: "label == %@ OR identifier == %@ OR label BEGINSWITH %@", name, name, name + ",")
        let button = app.buttons.matching(named).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), name)
        // The action bars sit outside the scroll view. Do not drag the page to reach them.
        let pages = app.scrollViews
        let page = pages.element(boundBy: max(0, pages.count - 1))
        let inPage = page.exists && page.buttons.matching(named).firstMatch.exists
        if inPage { reveal(button, in: page) }
        if inPage && button.isHittable && page.frame.contains(button.frame) {
            // Avoid a second automatic scroll on the last control of a large-type page.
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            button.tap()
        }
        if name == "Done" || name == "Close" {
            XCTAssertTrue(button.waitForNonExistence(timeout: 5), name)
        }
    }

    private func pick(_ name: String) {
        let control = app.switches[name].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5), name)
        let page = app.scrollViews.element(boundBy: app.scrollViews.count - 1)
        for _ in 0..<8 {
            if control.isHittable && page.frame.contains(control.frame) { break }
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.65))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.35)))
        }
        toggle(name)
    }

    private func type(_ text: String, into name: String) {
        let field = app.textFields[name].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), name)
        // With the software keyboard visible, a partial field can be hittable behind the action bar.
        let page = app.scrollViews.firstMatch
        if page.exists && !page.frame.contains(field.frame) { reveal(field, in: page) }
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

    private func toggle(_ name: String) {
        let control = app.switches[name].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5), name)
        XCTAssertEqual(control.value as? String, "0", name)
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 5), .completed, name)
    }

    private func value(of area: String) -> String? {
        let tile = app.buttons[area].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5), area)
        return tile.value as? String
    }

    private let headline = "Start Earning today"
    private let privacyLink = "Privacy Policy"

    func testSampleOffersCycleWithoutStartingSignIn() {
        app.launch()
        let offer = app.buttons["exampleOffer"]
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        for name in ["Booking.com", "Netflix", "Whole Foods", "American Express", "Uber", "DoorDash"] {
            XCTAssertTrue(offer.label.contains(name), offer.label)
            XCTAssertTrue(offer.label.contains("$1"), offer.label)
            capture(name)
            offer.tap()
        }
        XCTAssertTrue(offer.label.contains("Booking.com"))
        see(headline)
        XCTAssertEqual(app.textFields.count, 0)
    }

    private func checkSignInDetails() {
        see("How sign-in works")
        for detail in ["doesn’t ask Apple", "basic profile and email", "Resend", "separate account",
                       "coded account identifier and a session record", "even if you leave setup", "delete your account in Privacy"] {
            let predicate = NSPredicate(format: "label CONTAINS %@", detail)
            XCTAssertTrue(app.descendants(matching: .any).matching(predicate).firstMatch.exists, detail)
        }
    }

    func testSignInPrivacyIsOptionalAndDoesNotStartSignIn() {
        app.launch()
        capture("Sign-in")
        tap(privacyLink)
        checkSignInDetails()
        see("This offline demo creates no account and sends no email. Here’s how sign-in works when connected.")
        capture("Sign-in privacy")
        tap("Done")
        see(headline)
        XCTAssertEqual(app.textFields.count, 0)
        XCTAssertEqual(app.keyboards.count, 0)
        for method in ["Apple", "Google", "email"] {
            XCTAssertTrue(app.buttons["Continue with \(method)"].isHittable, method)
        }
    }

    func testSignInPrivacyWithoutOfflineFixture() {
        // Use a regular launch so this also exercises the automatic handoff to sign-in.
        app.launchArguments = []
        app.launch()
        see(headline)
        XCTAssertEqual(app.textFields.count, 0)
        tap(privacyLink)
        checkSignInDetails()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'offline demo'")).firstMatch.exists)
        tap("Done")
        see(headline)
    }

    private func signUp(with method: String = "Apple", year: String = "1990") {
        see(headline)
        XCTAssertEqual(app.textFields.count, 0)
        XCTAssertEqual(app.keyboards.count, 0)
        tap("Continue with \(method)")
        if method == "email" {
            type("pat@example.com", into: "Email")
            tap("Continue")
            type("246810", into: "6-digit code")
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
        see("Use your location?")
        tap("Not now")
        see("Know when an offer arrives")
        tap("Not now")
        see("No shortcuts added")
        tap("Continue")
        see("Privacy choices")
        tap("Continue")
        see("Check your answers")
    }

    func testEmailPath() {
        app.launch()
        see(headline)
        capture("Start")
        tap("Terms")
        see("Terms")
        tap("Done")
        tap("Privacy Policy")
        see("Privacy policy")
        tap("Done")
        XCTAssertEqual(app.keyboards.count, 0)
        tap("Continue with email")

        see("What’s your email?")
        tap("Continue")
        see("Enter a valid email address.")
        type("pat@example.com", into: "Email")
        capture("Email")
        tap("Continue")

        see("Enter the 6-digit code")
        tap("Back")
        see("What’s your email?")
        tap("Continue")
        type("111111", into: "6-digit code")
        see("That code does not match. Use the demo code shown above.")
        for _ in 0..<6 { app.typeText(XCUIKeyboardKey.delete.rawValue) }
        app.typeText("24681")
        capture("Email code")
        app.typeText("0")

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

        see("Use your location?")
        capture("Location")
        tap("Continue")
        answerPrompt("Allow While Using App", named: "Location system prompt")

        see("Know when an offer arrives")
        capture("Notifications")
        tap("Continue")
        answerPrompt("Allow", named: "Notifications system prompt")

        see("No shortcuts added")
        capture("Your sources, all off")
        tap("toggle-purchases")
        XCTAssertEqual(value(of: "purchases"), "Shortcut added")
        tap("toggle-assistants")
        tap("assistants")
        tap("Assistants I use on this phone")
        pick("Claude")
        pick("Gemini")
        for name in ["Siri", "ChatGPT", "Claude", "Gemini", "Muse", "Other"] {
            let expected = ["Claude", "Gemini"].contains(name) ? "1" : "0"
            XCTAssertEqual(app.switches[name].firstMatch.value as? String, expected, name)
        }
        capture("AI assistants")
        tap("Done")
        tap("rides")
        see("Rides & travel")
        capture("Rides and travel")
        tap("Done")
        XCTAssertEqual(value(of: "rides"), "Not added")
        see("2 shortcuts added")
        capture("Your sources, two on")
        tap("Continue")

        see("Privacy choices")
        for name in ["Join the reward program", "Use my precise location", "Share app analytics"] {
            XCTAssertEqual(app.switches[name].firstMatch.value as? String, "0", name)
        }
        toggle("Join the reward program")
        capture("Privacy choices")
        tap("Continue")

        see("Check your answers")
        see("Email (demo) · pat@example.com")
        see("Pat Lee")
        see("02/23/1990 · 18 or over")
        see("Missouri 63130")
        capture("Review")
        app.swipeUp()
        see("Shortcut added")
        see("Claude, Gemini")
        capture("Review, what you share")
        app.swipeUp()
        see("Joined · $0.25 simulated USD per accepted offer")
        capture("Review, privacy choices")
        tap("Finish setup")

        see("You’re set up, Pat")
        see("2 shortcuts added")
        capture("Set up")
        tap("Open Molterra")
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
        capture("Services")
        app.tabBars.buttons["Privacy"].tap()
        see("Sample category")
        capture("Privacy")
    }

    func testGooglePathSkipsEmailAndBackReturnsToStart() {
        app.launch()
        see(headline)
        tap("Continue with Google")
        see("What’s your legal name?")
        XCTAssertFalse(app.textFields["Email"].exists)
        tap("Back")
        see(headline)
        signUp(with: "Google")
        home()
        tap("Back")
        see("Where do you live?")
        tap("Continue")
        finishWithEverythingOff()
        see("Google (demo)")
        tap("Edit Privacy choices")
        see("Privacy choices")
        toggle("Share app analytics")
        tap("Continue")
        app.swipeUp()
        app.swipeUp()
        see("Agreed")
        tap("Finish setup")
        see("You’re set up, Pat")
        tap("Open Molterra")
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
    }

    func testSourceShortcutsAndShoppingChat() {
        app.launch()
        signUp(with: "Google")
        home()
        tap("Not now")
        tap("Not now")
        see("No shortcuts added")
        capture("Your sources")
        tap("Add all")
        see("6 shortcuts added")
        for area in ["purchases", "rides", "assistants", "places", "bills", "merchants"] {
            XCTAssertEqual(value(of: area), "Shortcut added")
        }
        tap("Remove all")
        see("No shortcuts added")
        tap("shoppingChat")
        XCTAssertTrue(app.buttons["scanReceipt"].firstMatch.waitForExistence(timeout: 5))
        capture("Shopping chat")
        tap("Instacart")
        tap("Send message")
        XCTAssertTrue(app.buttons["Groceries"].firstMatch.wait(for: \.isSelected, toEqual: true, timeout: 5))
        capture("Suggestion")
        tap("Dining")
        tap("Review category")
        see("Share Dining?")
        capture("Category review")
        tap("Edit answer")
        tap("Groceries")
        tap("Review category")
        tap("Try sharing Groceries")
        see("Demo complete")
        tap("Close")
        see("No shortcuts added")
        tap("rides")
        tap("Add shortcut")
        see("1 shortcut added")
        XCTAssertEqual(value(of: "rides"), "Shortcut added")
        tap("toggle-rides")
        see("No shortcuts added")
    }

    func testLargeTypeKeepsEveryStepReachable() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        see(headline)
        capture("Large type, start")
        tap(privacyLink)
        see("How sign-in works")
        tap("Done")
        tap("Continue with Google")
        type("Pat", into: "First name")
        type("Lee", into: "Last name")
        tap("Continue")
        type("04", into: "Month")
        type("23", into: "Day")
        type("1990", into: "Year")
        tap("Continue")
        home()
        see("Use your location?")
        tap("Not now")
        see("Know when an offer arrives")
        tap("Not now")
        see("Your sources")
        capture("Large type, chooser")
        tap("assistants")
        see("AI check-ins")
        tap("Add shortcut")
        capture("Large type, area sheet")
        tap("Done")
        XCTAssertEqual(value(of: "assistants"), "Shortcut added")
        tap("Continue")
        see("Privacy choices")
        tap("Continue")
        see("Check your answers")
        capture("Large type, review")
        tap("Finish setup")
        tap("Open Molterra")
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
    }

    func testUnderEighteenStopsAndKeepsNothing() {
        app.launch()
        let year = Calendar(identifier: .gregorian).component(.year, from: Date()) - 17
        signUp(with: "email", year: String(year))
        see("You’re not eligible right now")
        see("We have not kept your date of birth or any other answer you gave.")
        capture("Under 18 stop")
        XCTAssertFalse(app.buttons["Back"].exists)
        XCTAssertFalse(app.buttons["Continue"].exists)
        XCTAssertEqual(app.textFields.count, 0)
    }

    func testApplePathSkippingPermissionsWithEveryAreaOffStillFinishes() {
        app.launch()
        signUp()
        home()
        see("Use your location?")
        XCTAssertFalse(app.staticTexts["Optional. Next, iPhone asks for your permission."].exists)
        XCTAssertTrue(app.descendants(matching: .any)["mapAttribution"].firstMatch.exists)
        see("Example map. You can earn by sharing the types of places you visit.")
        capture("Example map before location permission")
        finishWithEverythingOff()
        see("Apple (demo)")
        see("Skipped · Typed ZIP used")
        see("Skipped · Offers wait in the inbox")
        app.swipeUp()
        see("No shortcuts added")
        app.swipeUp()
        see("Not joined")
        tap("Finish setup")
        tap("Open Molterra")
        XCTAssertTrue(app.buttons["Find offers"].waitForExistence(timeout: 5))
        tap("Find offers")
        tap("Try a sample offer")
        tap("Connect sample source")
        tap("Review offer")
        see("Sharing terms")
    }

    func testAccountDeletionReturnsToStart() {
        app.launch()
        signUp()
        home()
        finishWithEverythingOff()
        tap("Finish setup")
        tap("Open Molterra")
        app.tabBars.buttons["Privacy"].tap()
        tap("Sign-up receipt")
        see("Pat Lee")
        tap("Done")
        tap("Delete my account and answers")
        tap("Delete")
        see(headline)
        tap("Continue with Google")
        XCTAssertEqual(app.textFields["First name"].value as? String, "")
    }
}
