import CryptoKit
import XCTest
@testable import ConsumerStudy

final class DecisionHistoryTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPresetNamesAreUniqueAndEachHasAFixedRoute() {
        let rules = ShortcutRule.allCases.filter { $0.preset != nil }
        XCTAssertEqual(Set(rules.compactMap(\.preset)).count, 7)
        XCTAssertEqual(Set(rules), [.chatGPT, .claude, .gemini, .receiptEmail, .bookingEmail, .wallet, .message])
        XCTAssertTrue(rules.allSatisfy { !$0.needsNewTrigger && $0.draft.step != nil })
    }

    func testFixedRulesAreHintsOnlyAndDoNotCrossReminderChannels() throws {
        let ai: [ShortcutRule: DecisionSource] = [
            .chatGPT: .chatGPT, .gemini: .gemini, .claude: .claude,
            .chatGPTStep: .chatGPT, .geminiStep: .gemini, .claudeStep: .claude,
            .chatGPTAlert: .chatGPT, .geminiAlert: .gemini, .claudeAlert: .claude
        ]
        let purchase: [ShortcutRule: DecisionSource] = [
            .wallet: .wallet, .message: .message, .bookingEmail: .email, .receiptEmail: .email, .shoppingApp: .shoppingApp,
            .hotelAlert: .notification, .orderAlert: .notification, .rideAlert: .notification, .flightAlert: .notification,
            .renewalAlert: .notification, .otherAlert: .notification, .screenshot: .personal
        ]
        let topics: [ShortcutRule: DecisionTopic] = [
            .bookingEmail: .hotels, .hotelAlert: .hotels, .orderAlert: .shopping, .rideAlert: .rides,
            .flightAlert: .travel, .renewalAlert: .subscriptions
        ]
        XCTAssertEqual(ShortcutRule.allCases.count, ai.count + purchase.count)
        for rule in ShortcutRule.allCases {
            let isPurchase = purchase[rule] != nil
            XCTAssertEqual(rule.purchase, isPurchase)
            XCTAssertEqual(rule.draft, DecisionDraft(topic: topics[rule],
                                                     source: try XCTUnwrap(ai[rule] ?? purchase[rule]),
                                                     step: rule == .screenshot ? nil : isPurchase ? .purchase : .research))
            XCTAssertEqual(ShortcutRule.resolve(rule.rawValue, purchase: isPurchase, delivered: now, now: now), rule)
            XCTAssertNil(ShortcutRule.resolve(rule.rawValue, purchase: !isPurchase, delivered: now, now: now))
            for age in [-1.0, 86_400.0] {
                XCTAssertNil(ShortcutRule.resolve(rule.rawValue, purchase: isPurchase, delivered: now, now: now.addingTimeInterval(age)))
            }
            if !isPurchase { XCTAssertEqual(rule.draft.source.attribution, "Reported by you") }
        }
        for label in [nil, "appleModel", "checkoutOffer", "Hi, here is your order"] as [String?] {
            XCTAssertNil(ShortcutRule.resolve(label, purchase: false, delivered: now, now: now))
        }
    }

    func testOrdinaryInputsCannotClaimADirectModelResponse() throws {
        XCTAssertFalse(DecisionSource.editable.contains(.appleModel))
        let reported = DecisionDraft.suggest("Apple on-device model recommends a hotel")
        XCTAssertNotEqual(reported.source, .appleModel)
        var diary = DecisionHistory()
        for step in DecisionDraft.Step.allCases {
            let forged = DecisionDraft(topic: .hotels, source: .appleModel, step: step)
            XCTAssertThrowsError(try diary.add(forged, at: now))
        }
        XCTAssertTrue(diary.entries.isEmpty)
        var hint = ShortcutRule.chatGPTStep.draft
        hint.topic = .hotels
        hint.source = .gemini
        try diary.add(hint, at: now)
        let entry = try XCTUnwrap(diary.entries.first)
        XCTAssertNil(entry.offer)
        XCTAssertEqual(entry.source, .gemini)
        XCTAssertEqual(entry.source.attribution, "Reported by you")
        var purchase = ShortcutRule.bookingEmail.draft
        XCTAssertNil(purchase.related)
        XCTAssertEqual(diary.matches(purchase.topic, at: now), [entry])
        purchase.related = entry.id
        try diary.add(purchase, at: now)
        XCTAssertEqual(diary.entries.first?.related, entry.id)
    }

    func testEmptyAndOversizeQuestionsCannotRecordAnAnswer() async {
        for input in ["  \n ", String(repeating: "a", count: 301)] {
            do {
                _ = try await DeviceAnswer.ask(input, topic: .hotels)
                XCTFail("Question should have failed locally")
            } catch DeviceAnswer.Failure.empty {} catch { XCTFail("Unexpected error") }
        }
    }

    func testOldAndNewClientsCanOpenMixedHistory() throws {
        struct LegacyStep: Codable {
            enum Source: String, Codable {
                case other = "Other", chatGPT = "ChatGPT"
            }
            let id: UUID
            let saved: Date
            let topic: DecisionTopic
            let source: Source
            let step: DecisionDraft.Step
        }
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        var diary = DecisionHistory()
        try diary.add(.init(topic: .hotels, source: .chatGPT, step: .research), at: now)
        for source in [DecisionSource.message, .wallet, .shoppingApp] {
            try diary.add(.init(topic: .hotels, source: source, step: .purchase), at: now)
        }
        let data = try encoder.encode(diary.entries)
        XCTAssertEqual(try decoder.decode([DecisionHistory.Entry].self, from: data), diary.entries)
        let previous = try decoder.decode([LegacyStep].self, from: data)
        XCTAssertEqual(previous.map(\.source), [.other, .other, .other, .chatGPT])
        let reopened = try decoder.decode([DecisionHistory.Entry].self, from: encoder.encode(previous))
        XCTAssertEqual(reopened.map(\.source), [.other, .other, .other, .chatGPT])
        XCTAssertEqual(reopened.map(\.id), diary.entries.map(\.id))
        XCTAssertEqual(DecisionSource.appleModel.originalSource, .other)
    }

    func testInputsStayPrivateAndLinksAreNeverAutomatic() throws {
        let search = DecisionDraft.suggest("ChatGPT • What hotel should I stay at?")
        XCTAssertEqual(search, DecisionDraft(topic: .hotels, source: .chatGPT, step: .research))
        var booking = DecisionDraft.suggest("Inbox • Your Marriott reservation is confirmed. Private plan 328")
        XCTAssertEqual(booking, DecisionDraft(topic: .hotels, source: .email, step: .purchase))
        XCTAssertEqual(booking.topic?.category, .other)
        var history = DecisionHistory()
        try history.add(search, at: now)
        XCTAssertNil(booking.related)
        let earlier = try XCTUnwrap(history.matches(.hotels, at: now).first)
        booking.related = earlier.id
        XCTAssertThrowsError(try history.add(booking, at: now.addingTimeInterval(-10)))
        booking.topic = .shopping
        XCTAssertThrowsError(try history.add(booking, at: now))
        booking.topic = .hotels
        let offer = UUID()
        try history.add(booking, offer: offer, at: now.addingTimeInterval(100))
        XCTAssertTrue(history.matches(.hotels, at: now).isEmpty)
        XCTAssertThrowsError(try history.add(booking, at: now))
        let stored = String(decoding: try JSONEncoder().encode(history.entries), as: UTF8.self)
        for word in ["Marriott", "stay at", "private plan"] { XCTAssertFalse(stored.localizedCaseInsensitiveContains(word)) }
        try history.purge(at: earlier.expiry)
        XCTAssertEqual(history.entries.count, 1)
        XCTAssertNil(history.entries.first?.related)
        XCTAssertEqual(history.entries.first?.offer, offer)
        try history.purge(at: earlier.expiry.addingTimeInterval(100))
        XCTAssertTrue(history.entries.isEmpty)
    }

    func testAuthenticatedReopenIsolationAndDuplicateFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let scope = Data(repeating: 8, count: 32)
        var a = try DecisionHistory(directory: root, scope: scope, now: now)
        let url = root.appendingPathComponent("booking.txt")
        try Data("Inbox hotel booking confirmed".utf8).write(to: url)
        let point = try await ReceiptFolder.importOne(url)
        let offer = UUID()
        try a.add(point, offer: offer, at: now)
        let other = try DecisionHistory(directory: root, scope: Data(repeating: 7, count: 32), now: now)
        XCTAssertTrue(other.entries.isEmpty)
        XCTAssertThrowsError(try DecisionHistory(directory: root, scope: Data(), now: now))
        var restored = try DecisionHistory(directory: root, scope: scope, now: now)
        XCTAssertEqual(restored.entries, a.entries)
        XCTAssertThrowsError(try restored.add(point, offer: UUID(), at: now))
        XCTAssertThrowsError(try restored.add(.init(topic: .food, step: .purchase), offer: offer, at: now))
        try restored.clear()
        XCTAssertTrue(try DecisionHistory(directory: root, scope: scope, now: now).entries.isEmpty)
    }

    func testHistoryFingerprintsDoNotFillTheFolderLimitAndUnreadableArchivesCanBeErased() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let scope = Data(repeating: 6, count: 32)
        var diary = try DecisionHistory(directory: root, scope: scope, now: now)
        for i in 0..<20 {
            let url = root.appendingPathComponent("a\(i).txt")
            try Data("chatgpt compare hotels \(i)".utf8).write(to: url)
            try diary.add(try await ReceiptFolder.importOne(url), at: now)
        }
        try Data("hotel booking confirmed".utf8).write(to: root.appendingPathComponent("z.txt"))
        let scan = try await ReceiptFolder.scan(root, previous: [], reviewed: Set(diary.entries.compactMap(\.fingerprint)))
        XCTAssertEqual(scan.receipts.map(\.name), ["z.txt"])
        let md = root.appendingPathComponent("source.md")
        try Data("compare flights".utf8).write(to: md)
        let flight = try await ReceiptFolder.importOne(md)
        XCTAssertEqual(flight.topic, .travel)
        let directory = root.appendingPathComponent("PrivateHistory")
        let path = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first)
        try Data("unreadable".utf8).write(to: path)
        XCTAssertThrowsError(try DecisionHistory(directory: root, scope: scope, now: now))
        try DecisionHistory.eraseArchive(directory: root, scope: scope)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))
    }

    func testAmbiguousAndCanceledInputs() {
        XCTAssertNil(DecisionDraft.suggest("hotel flight booking confirmed").topic)
        XCTAssertNil(DecisionDraft.suggest("hotel booking confirmed, then cancelled").step)
        XCTAssertNil(DecisionDraft.suggest("email regarding a charge").step)
        XCTAssertEqual(DecisionDraft.suggest("Uber Eats order confirmed").topic, .food)
        XCTAssertEqual(DecisionDraft.suggest("concert tickets").topic, .activities)
        XCTAssertEqual(DecisionDraft.suggest("Compare sneakers").topic, .shopping)
        XCTAssertNil(DecisionDraft.suggest("claudette").topic)
        XCTAssertThrowsError(try DecisionHistory().validate(DecisionDraft(), at: now))
    }
}
