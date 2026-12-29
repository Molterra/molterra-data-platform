import Foundation
import XCTest
@testable import ConsumerStudy

final class OnboardingTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))! }

    func testRemindersHaveNoQuestionPayloadAndDoNotCountAsContributions() {
        var session = AssistantCheckIns()
        XCTAssertEqual(ReminderPolicy.evaluate(enabled: false, authorized: true, lastAlert: nil, now: now), .off)
        XCTAssertEqual(ReminderPolicy.evaluate(enabled: true, authorized: false, lastAlert: nil, now: now), .blocked)
        XCTAssertEqual(ReminderPolicy.evaluate(enabled: true, authorized: true, lastAlert: nil, now: now), .ready)
        XCTAssertEqual(ReminderPolicy.evaluate(enabled: true, authorized: true, lastAlert: now, now: now), .recent)
        XCTAssertEqual(ReminderPolicy.evaluate(enabled: true, authorized: true, lastAlert: now,
                                                now: now.addingTimeInterval(1800)), .ready)
        XCTAssertEqual(ReminderPolicy.body, "Bought something? Review a category for a possible $0.25 simulated credit.")
        XCTAssertEqual(session.questions, 0)
        session.confirm()
        XCTAssertEqual(session.summary, "1 question confirmed")
        session.confirm()
        XCTAssertEqual(session.summary, "2 questions confirmed")
        session = AssistantCheckIns()
        XCTAssertEqual(session.questions, 0)
    }

    func testEverythingStartsOff() {
        let answers = Onboarding()
        XCTAssertTrue(answers.areas.isEmpty)
        XCTAssertEqual(answers.picture, "No shortcuts added")
        XCTAssertFalse(answers.rewardProgram)
        XCTAssertFalse(answers.preciseLocation)
        XCTAssertFalse(answers.analytics)
        XCTAssertEqual(answers.location, .notAsked)
        XCTAssertEqual(answers.notifications, .notAsked)
        XCTAssertFalse(Onboarding.LifeArea.allCases.map(\.rawValue).contains { $0.contains("health") })
    }

    func testAppleAndGoogleSkipTheEmailSteps() {
        var answers = Onboarding()
        XCTAssertEqual(answers.step(after: .start), .name)
        answers.choose(.email)
        XCTAssertNil(answers.signIn)
        XCTAssertEqual(answers.step(after: .start), .email)
        XCTAssertEqual(answers.step(after: .email), .code)
        XCTAssertFalse(answers.signIn(email: "not an email"))
        XCTAssertFalse(answers.signIn(email: "a@b"))
        XCTAssertTrue(answers.signIn(email: " Pat@Example.com "))
        XCTAssertEqual(answers.signIn, .email("pat@example.com"))
        XCTAssertFalse(answers.accepts(code: "000000"))
        XCTAssertTrue(answers.accepts(code: Onboarding.demoCode))
        for (method, signIn) in [(Onboarding.Method.apple, Onboarding.SignIn.apple), (.google, .google)] {
            answers.choose(method)
            XCTAssertEqual(answers.signIn, signIn)
            XCTAssertEqual(answers.step(after: .start), .name)
            XCTAssertEqual(answers.step(before: .name), .start)
            XCTAssertFalse(answers.steps.contains(.email) || answers.steps.contains(.code))
            XCTAssertEqual(answers.receipt().first?.value, "\(method.rawValue) (demo)")
        }
        answers.choose(.email)
        XCTAssertNil(answers.signIn)
        XCTAssertNil(answers.step(before: .start))
        XCTAssertNil(answers.step(after: .review))
    }

    func testBirthDateMustBeRealAndAdult() {
        var answers = Onboarding()
        for (month, day, year) in [("2", "30", "1990"), ("13", "1", "1990"), ("1", "1", "2030"), ("1", "1", "1800"), ("", "1", "1990"), ("1", "1", "90")] {
            XCTAssertEqual(answers.setBirth(month: month, day: day, year: year, now: now, calendar: calendar), .invalid)
        }
        XCTAssertNil(answers.birth)
        XCTAssertEqual(answers.setBirth(month: "12", day: "23", year: "2008", now: now, calendar: calendar), .adult)
        XCTAssertNotNil(answers.birth)
        XCTAssertFalse(answers.ineligible)
    }

    func testUnderAgeAnswerKeepsNothing() {
        var answers = Onboarding()
        XCTAssertTrue(answers.signIn(email: "pat@example.com"))
        XCTAssertTrue(answers.setName(first: "Pat", last: "Lee"))
        XCTAssertEqual(answers.setBirth(month: "12", day: "24", year: "2008", now: now, calendar: calendar), .underAge)
        XCTAssertTrue(answers.ineligible)
        XCTAssertNil(answers.birth)
        XCTAssertNil(answers.name)
        XCTAssertNil(answers.signIn)
    }

    func testHomeIsAUnitedStatesStateAndZIP() {
        var answers = Onboarding()
        XCTAssertFalse(answers.setHome(state: "Ontario", zip: "63130"))
        XCTAssertFalse(answers.setHome(state: "MO", zip: "6313"))
        XCTAssertFalse(answers.setHome(state: "MO", zip: "63130-1234"))
        XCTAssertTrue(answers.setHome(state: " mo ", zip: "63130"))
        XCTAssertEqual(answers.state, "Missouri")
        XCTAssertTrue(answers.setHome(state: "district of columbia", zip: "20001"))
        XCTAssertEqual(Onboarding.states.count, 51)
    }

    func testEachLifeAreaIsItsOwnChoice() {
        var answers = Onboarding()
        answers.toggle(.claude)
        XCTAssertTrue(answers.areas.isEmpty)
        XCTAssertTrue(answers.assistants.isEmpty)
        answers.turnOn(.assistants, at: now)
        answers.turnOn(.assistants, at: now.addingTimeInterval(60))
        XCTAssertEqual(answers.areas[.assistants]?.addedAt, now)
        answers.toggle(.claude)
        answers.toggle(.muse)
        answers.toggle(.muse)
        XCTAssertEqual(answers.status(of: .assistants), "Shortcut added")
        XCTAssertEqual(answers.assistants, [.claude])
        XCTAssertEqual(answers.picture, "1 shortcut added")
        XCTAssertEqual(answers.status(of: .purchases), "Not added")
        answers.turnOff(.assistants)
        XCTAssertTrue(answers.assistants.isEmpty)
        XCTAssertEqual(answers.picture, "No shortcuts added")
    }

    func testReceiptListsEveryAnswerAndChoice() {
        var answers = Onboarding()
        XCTAssertTrue(answers.signIn(email: "pat@example.com"))
        XCTAssertTrue(answers.setName(first: " Pat ", last: "Lee"))
        XCTAssertEqual(answers.setBirth(month: "4", day: "23", year: "1990", now: now, calendar: calendar), .adult)
        XCTAssertTrue(answers.setHome(state: "MO", zip: "63130"))
        answers.location = .skipped
        answers.notifications = .denied
        answers.turnOn(.purchases, at: now)
        answers.rewardProgram = true
        let receipt = Dictionary(uniqueKeysWithValues: answers.receipt().map { ($0.title, $0.value) })
        XCTAssertEqual(receipt["Sign-in"], "Email (demo) · pat@example.com")
        XCTAssertEqual(receipt["Legal name"], "Pat Lee")
        XCTAssertEqual(receipt["Date of birth"], "04/23/1990 · 18 or over")
        XCTAssertEqual(receipt["Home"], "Missouri 63130")
        XCTAssertEqual(receipt["Location services"], "Skipped · Typed ZIP used")
        XCTAssertEqual(receipt["Notifications"], "Not allowed · Offers wait in the inbox")
        XCTAssertEqual(receipt["Purchases and receipts"], "Shortcut added")
        XCTAssertEqual(receipt["In-store shopping"], "Not added")
        XCTAssertEqual(receipt["Reward program"], "Joined · $0.25 simulated USD per accepted offer")
        XCTAssertEqual(receipt["Precise location"], "Not agreed")
        XCTAssertEqual(receipt["App analytics"], "Not agreed")
        XCTAssertNil(receipt["Assistants you use"])
    }

    func testAddAllIsReversibleAndDoesNotGrantPermissions() {
        var answers = Onboarding()
        answers.setAllSources(true, at: now)
        answers.toggle(.gemini)
        answers.setAllSources(true, at: now.addingTimeInterval(60))
        XCTAssertEqual(answers.areas[.assistants]?.addedAt, now)
        XCTAssertEqual(answers.assistants, [.gemini])
        XCTAssertEqual(answers.picture, "6 shortcuts added")
        XCTAssertFalse(answers.analytics || answers.preciseLocation || answers.rewardProgram)
        XCTAssertEqual(answers.location, .notAsked)
        answers.setAllSources(false, at: now)
        XCTAssertTrue(answers.areas.isEmpty)
        XCTAssertTrue(answers.assistants.isEmpty)
        XCTAssertEqual(Set(answers.receipt().map(\.section)), Set(Onboarding.Section.allCases))
    }

    func testShoppingChatClarifiesAndNeverEchoesOCR() {
        var chat = ShoppingChat()
        chat.respond(to: "   ")
        XCTAssertTrue(chat.turns.isEmpty)
        chat.respond(to: "I shop at Target")
        XCTAssertTrue(chat.suggestions.isEmpty)
        XCTAssertTrue(chat.turns[0].reply.contains("What do you usually buy"))
        chat.respond(to: "mostly groceries and dinner")
        XCTAssertEqual(chat.suggestions, [.groceries, .dining])
        chat.respond(to: "Uber Eats · $19", scan: true)
        XCTAssertEqual(chat.suggestions, [.dining])
        XCTAssertEqual(chat.turns.last?.message, "Scanned a picture")
        XCTAssertFalse(chat.turns.last!.reply.contains("19"))
        XCTAssertEqual(PurchaseCategory.suggestions(in: "gastronomy, cabinet, rice"), [])
        XCTAssertEqual(PurchaseCategory.suggestions(in: "LYFT and Netflix"), [.transport, .other])
        XCTAssertEqual(PurchaseCategory.suggestions(in: "Trader Joe’s"), [.groceries])
    }

    func testAWholeDateInOneBoxIsSplit() throws {
        let parts = try XCTUnwrap(Onboarding.birthParts(in: "4/23/1990"))
        XCTAssertEqual([parts.month, parts.day, parts.year], ["04", "23", "1990"])
        XCTAssertEqual(Onboarding.birthParts(in: "04-23-1990")?.day, "23")
        XCTAssertNil(Onboarding.birthParts(in: "04231990"))
        XCTAssertNil(Onboarding.birthParts(in: "4/23/90"))
        var answers = Onboarding()
        XCTAssertEqual(answers.setBirth(month: parts.month, day: parts.day, year: parts.year, now: now), .adult)
    }
}
