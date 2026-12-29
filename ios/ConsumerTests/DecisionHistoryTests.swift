import CryptoKit
import XCTest
@testable import ConsumerStudy

final class DecisionHistoryTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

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
