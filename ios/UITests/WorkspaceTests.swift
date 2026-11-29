import XCTest

final class WorkspaceTests: XCTestCase {
    func testLocalRecordingRemovalWithMissingSidecarKeepsTheWorkspaceMeeting() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-deletion-preview", "--missing-sidecar"]
        app.launch()
        openRecordingLibrary(app)
        app.staticTexts["Saved recording 1"].tap()
        let remove = app.buttons["remove-local-recording"]
        for _ in 0..<4 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        app.alerts.buttons["Keep"].tap()
        XCTAssertTrue(app.staticTexts["Saved recording 1"].exists)
        remove.tap()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(app.staticTexts["On this iPhone"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Saved recording 1"].exists)
        app.tabBars.buttons["Meetings"].tap()
        XCTAssertTrue(app.staticTexts["The onsite visit"].waitForExistence(timeout: 10))
    }

    func testOlderLocalRecordingsCanBeOpenedAndRemoved() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-deletion-preview"]
        app.launch()
        openRecordingLibrary(app)
        let old = app.staticTexts["Saved recording 6"]
        for _ in 0..<4 where !old.isHittable { app.swipeUp() }
        XCTAssertTrue(old.exists)
        old.tap()
        let remove = app.buttons["remove-local-recording"]
        for _ in 0..<4 where !remove.isHittable { app.swipeUp() }
        remove.tap(); app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(app.staticTexts["On this iPhone"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Saved recording 6"].exists)
    }

    func testWorkspaceMeetingDeletionRequiresConfirmationAndRefreshesBothTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-deletion-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Meetings"].tap()
        XCTAssertTrue(app.staticTexts["The onsite visit"].waitForExistence(timeout: 10))
        app.staticTexts["The onsite visit"].tap()
        XCTAssertTrue(app.buttons["delete-meeting"].waitForExistence(timeout: 10))
        app.buttons["delete-meeting"].tap()
        app.buttons["Keep meeting"].tap()
        XCTAssertTrue(app.staticTexts["Agreed in the room"].exists)
        app.buttons["delete-meeting"].tap()
        app.alerts.buttons["Delete meeting"].tap()
        XCTAssertTrue(app.staticTexts["No meetings yet"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Today"].tap()
        // Trigger a fresh load: even the legacy fixture inventory still has the
        // deleted row, but Today must use the same deletion-aware notes ledger.
        app.swipeDown(); app.swipeDown()
        app.swipeUp()
        XCTAssertFalse(app.staticTexts["The onsite visit"].exists)
        XCTAssertFalse(app.staticTexts["Saved recording 1"].exists)
    }

    func testRejectedMeetingDeletionKeepsItsNoteAndLocalRecording() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-deletion-preview", "--meeting-delete-failure"]
        app.launch()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Meetings"].tap()
        XCTAssertTrue(app.staticTexts["The onsite visit"].waitForExistence(timeout: 10))
        app.staticTexts["The onsite visit"].tap()
        app.buttons["delete-meeting"].tap()
        app.alerts.buttons["Delete meeting"].tap()
        XCTAssertTrue(app.alerts["Couldn’t delete this meeting"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["You do not have permission to delete this meeting."].exists)
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["Agreed in the room"].exists)
        app.tabBars.buttons["Today"].tap()
        openRecordingLibrary(app)
        XCTAssertTrue(app.staticTexts["Saved recording 1"].exists)
    }

    private func openRecordingLibrary(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        let all = app.buttons["All recordings on this iPhone"]
        for _ in 0..<5 where !all.isHittable { app.swipeUp() }
        XCTAssertTrue(all.exists)
        all.tap()
        XCTAssertTrue(app.staticTexts["On this iPhone"].waitForExistence(timeout: 10))
    }

    func testFailedResumeStopsRecordingUIAndAllowsDismissal() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-preview", "--recording-failure"]
        app.launch()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 15))
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.staticTexts["Recording stopped"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Stopped"].exists)
        XCTAssertFalse(app.buttons["Pause"].isEnabled)
        XCTAssertFalse(app.buttons["Resume"].exists)
        XCTAssertTrue(app.staticTexts["The microphone couldn’t resume. Start a new recording."].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 5))
    }

    func testRecordingWaveformStopsAndResumesWithTheControls() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-preview"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Figma · Onsite pilot"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Resume"].exists)
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.staticTexts["Recording"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Pause"].exists)
    }

    func testAccountDeletionReportsUnattributedLocalRecordingFiles() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--unreadable-recording"]
        app.launch()
        openAccountDeletion(app)
        let email = app.textFields["Account email"]
        email.tap(); email.typeText("fixture@example.com")
        app.swipeUp()
        app.buttons["delete-account-submit"].tap()
        app.alerts.buttons["Delete permanently"].tap()
        XCTAssertTrue(app.staticTexts["Welcome back."].waitForExistence(timeout: 10))
        let warning = "Your account was deleted. Some local files or sign-in details could not be removed. Remove Molterra from this iPhone to clear its local recordings."
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", warning)).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Your account has been deleted."].exists)
    }

    func testPasswordSignInStillRequiresAnMFAChallenge() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--sign-in-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["Sign in with password"].waitForExistence(timeout: 10))
        app.buttons["Sign in with password"].tap()
        let email = app.textFields["Work email"]
        email.tap(); email.typeText("fixture@example.com")
        let password = app.secureTextFields["Password"]
        password.tap(); password.typeText("non-secret-fixture")
        app.buttons["Sign in"].tap()
        XCTAssertTrue(app.staticTexts["Verify your identity."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["Sign-in code"].exists)
        XCTAssertFalse(app.secureTextFields["Password"].exists)
        XCTAssertFalse(app.buttons["record-conversation"].exists)
    }

    func testAIProcessingRequiresPermissionBeforePendingRecordingsSync() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--privacy-preview", "--sync-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Memory"].tap()
        XCTAssertTrue(app.staticTexts["Figma"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Figma · Synced conversation"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Today"].tap()
        app.buttons["Review AI processing"].tap()
        XCTAssertTrue(app.staticTexts["Before you record"].waitForExistence(timeout: 10))
        app.swipeUp()
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.buttons["Review AI processing"].waitForExistence(timeout: 10))
        app.buttons["Review AI processing"].tap()
        app.swipeUp()
        app.buttons["Allow AI processing"].tap()
        app.tabBars.buttons["Memory"].tap()
        XCTAssertTrue(app.staticTexts["Figma · Synced conversation"].waitForExistence(timeout: 25))
    }

    func testAccountDeletionRequiresConfirmationAndClearsTheSession() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        openAccountDeletion(app)
        XCTAssertFalse(app.buttons["delete-account-submit"].isEnabled)
        let email = app.textFields["Account email"]
        email.tap(); email.typeText("fixture@example.com")
        app.swipeUp()
        app.buttons["delete-account-submit"].tap()
        app.alerts.buttons["Keep account"].tap()
        XCTAssertTrue(app.textFields["Account email"].exists)
        app.buttons["delete-account-submit"].tap()
        app.alerts.buttons["Delete permanently"].tap()
        XCTAssertTrue(app.staticTexts["Welcome back."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Your account has been deleted."].exists)
    }

    func testRejectedAccountDeletionKeepsTheAccountAvailable() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--delete-failure"]
        app.launch()
        openAccountDeletion(app)
        let email = app.textFields["Account email"]
        email.tap(); email.typeText("fixture@example.com")
        app.swipeUp()
        app.buttons["delete-account-submit"].tap()
        app.alerts.buttons["Delete permanently"].tap()
        XCTAssertTrue(app.staticTexts["Transfer your shared workspace before deleting this account."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["Account email"].exists)
        XCTAssertFalse(app.staticTexts["Welcome back."].exists)
    }

    private func openAccountDeletion(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Account"].waitForExistence(timeout: 15))
        app.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["Privacy policy"].exists || app.links["Privacy policy"].exists)
        let deletion = app.buttons["Delete account"]
        for _ in 0..<3 where !deletion.isHittable { app.swipeUp() }
        deletion.tap()
        XCTAssertTrue(app.textFields["Account email"].waitForExistence(timeout: 10))
    }

    func testAutomaticRefreshPreservesOlderMeetingPagesAndSearchResetsHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--history-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Meetings"].tap()
        let more = app.buttons["Load more meetings"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        XCTAssertTrue(app.staticTexts["An older conversation"].waitForExistence(timeout: 10))
        // Wait for the real app-level refresh. The second page must be fetched
        // through its new cursor, rather than kept stale or dropped entirely.
        XCTAssertTrue(app.staticTexts["Older conversation updated"].waitForExistence(timeout: 45))
        XCTAssertTrue(app.staticTexts["Latest conversation updated"].exists)
        XCTAssertTrue(app.staticTexts["2 meetings"].exists)
        let search = app.textFields["Search conversations"]
        search.tap(); search.typeText("Northstar")
        XCTAssertTrue(app.staticTexts["Search match"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["1 meeting"].exists)
        XCTAssertFalse(app.staticTexts["Older conversation updated"].exists)
    }

    func testSyncContinuesOnMemoryTabAndRefreshesSharedResults() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--sync-preview"]
        app.launch()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Memory"].tap()
        XCTAssertTrue(app.staticTexts["Figma"].waitForExistence(timeout: 5))
        // This name appears only after a second upload-status poll completes,
        // followed by a fresh memory request, while Today is not selected.
        XCTAssertTrue(app.staticTexts["Figma · Synced conversation"].waitForExistence(timeout: 25))
    }

    func testRecordingLayoutAndInsightSource() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-preview"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Figma · Onsite pilot"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Finish"].isHittable)
        XCTAssertTrue(app.buttons["Pause"].isHittable)
        let recording = XCTAttachment(screenshot: app.screenshot())
        recording.name = "Recording"; recording.lifetime = .keepAlways; add(recording)
        app.swipeUp()
        XCTAssertTrue(app.buttons["live-insight"].waitForExistence(timeout: 10))
        app.buttons["live-insight"].tap()
        XCTAssertTrue(app.buttons["Open original source"].waitForExistence(timeout: 10))
        let insight = XCTAttachment(screenshot: app.screenshot())
        insight.name = "Sourced insight"; insight.lifetime = .keepAlways; add(insight)
        app.buttons["Open original source"].tap()
        XCTAssertTrue(app.staticTexts["Agreed in the room"].waitForExistence(timeout: 10))
    }

    func testWorkspaceMeetingAndMemoryNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["record-conversation"].waitForExistence(timeout: 15))
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Today"; home.lifetime = .keepAlways; add(home)
        app.tabBars.buttons["Meetings"].tap()
        XCTAssertTrue(app.staticTexts["The onsite visit"].waitForExistence(timeout: 10))
        let meetings = XCTAttachment(screenshot: app.screenshot())
        meetings.name = "Meetings"; meetings.lifetime = .keepAlways; add(meetings)
        app.staticTexts["The onsite visit"].tap()
        XCTAssertTrue(app.staticTexts["Agreed in the room"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Share note"].exists)
        let note = XCTAttachment(screenshot: app.screenshot())
        note.name = "Meeting note"; note.lifetime = .keepAlways; add(note)
        app.buttons["Read the transcript"].tap()
        XCTAssertTrue(app.staticTexts["Dana will send the pilot brief."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Share transcript"].exists)
        let transcript = XCTAttachment(screenshot: app.screenshot())
        transcript.name = "Transcript"; transcript.lifetime = .keepAlways; add(transcript)
        app.tabBars.buttons["Memory"].tap()
        XCTAssertTrue(app.staticTexts["Figma"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Notion"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Stripe"].exists)
        let directory = XCTAttachment(screenshot: app.screenshot())
        directory.name = "Companies"; directory.lifetime = .keepAlways; add(directory)
        app.staticTexts["Figma"].tap()
        XCTAssertTrue(app.staticTexts["The client wants an onsite pilot."].waitForExistence(timeout: 10))
        let memory = XCTAttachment(screenshot: app.screenshot())
        memory.name = "Workspace memory"; memory.lifetime = .keepAlways; add(memory)
    }
    func testLargeTextRecordingControlsAndCompanyNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--recording-preview", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["Finish"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Finish"].isHittable)
        XCTAssertTrue(app.buttons["Pause"].isHittable)
        let recording = XCTAttachment(screenshot: app.screenshot())
        recording.name = "Recording at accessibility text size"; recording.lifetime = .keepAlways; add(recording)
        app.buttons["Keep recording and return to meetings"].tap()
        app.tabBars.buttons["Memory"].tap()
        XCTAssertTrue(app.staticTexts["Notion"].waitForExistence(timeout: 10))
        app.swipeUp()
        app.staticTexts["Notion"].tap()
        XCTAssertTrue(app.staticTexts["The team is preparing its shared workspace."].waitForExistence(timeout: 10))
    }

    func testSignInTypographyAndCodeEntry() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--sign-in-preview"]
        app.launch()
        let email = app.textFields["Work email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        let signIn = XCTAttachment(screenshot: app.screenshot())
        signIn.name = "Sign in"; signIn.lifetime = .keepAlways; add(signIn)
        email.tap()
        email.typeText("alex@northstar.studio")
        app.buttons["Continue with email"].tap()
        XCTAssertTrue(app.textFields["Sign-in code"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Enter the code sent to alex@northstar.studio."].exists)
        app.swipeDown()
        let code = XCTAttachment(screenshot: app.screenshot())
        code.name = "Email code"; code.lifetime = .keepAlways; add(code)
    }

    func testLongNamesAndMeetingTypography() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--long-copy"]
        app.launch()
        XCTAssertTrue(app.buttons["Account"].waitForExistence(timeout: 10))
        app.buttons["Account"].tap()
        XCTAssertTrue(app.staticTexts["Alexandria Montserrat de la Vega"].waitForExistence(timeout: 10))
        let account = XCTAttachment(screenshot: app.screenshot())
        account.name = "Account with long name"; account.lifetime = .keepAlways; add(account)
        app.buttons["Done"].tap()
        app.tabBars.buttons["Meetings"].tap()
        let title = "The onsite visit — planning the autumn launch with the international customer experience team"
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10))
        app.staticTexts[title].tap()
        let heading = app.staticTexts["meeting-title"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        XCTAssertEqual(heading.label, title)
        XCTAssertGreaterThan(heading.frame.height, 80)
        let note = XCTAttachment(screenshot: app.screenshot())
        note.name = "Long meeting title"; note.lifetime = .keepAlways; add(note)
        app.tabBars.buttons["Memory"].tap()
        XCTAssertTrue(app.staticTexts["Figma · International Customer Experience"].waitForExistence(timeout: 10))
        let companies = XCTAttachment(screenshot: app.screenshot())
        companies.name = "Long company name"; companies.lifetime = .keepAlways; add(companies)
    }

}
