import Foundation
import XCTest
@testable import ConsumerStudy

private final class MockAPI: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        var status = 201
        var body = #"{"token":"mcs_0123456789012345678901234567890123456789012"}"#
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 2048)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                guard n > 0 else { break }
                data.append(contentsOf: buffer.prefix(n))
            }
        }
        let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if url.path.hasPrefix("/v1/session/") { XCTAssertNil(request.value(forHTTPHeaderField: "Authorization")) }
        else { XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer mcs_") == true) }
        switch (request.httpMethod, url.path) {
        case ("POST", "/v1/session/apple"):
            XCTAssertEqual(fields?["identityToken"] as? String, "apple-proof")
            XCTAssertNotNil(UUID(uuidString: fields?["nonce"] as? String ?? ""))
        case ("POST", "/v1/session/google"): XCTAssertEqual(fields?["idToken"] as? String, "google-proof")
        case ("POST", "/v1/session/email/code"):
            XCTAssertEqual(fields?["email"] as? String, "pat@example.com")
            status = 202
            body = "{}"
        case ("POST", "/v1/session/email"):
            XCTAssertEqual(fields?["email"] as? String, "pat@example.com")
            if fields?["code"] as? String != "123456" { status = 401 }
        case ("POST", "/v1/shopping-offer"), ("POST", "/v1/offers/00000000-0000-4000-8000-000000000123/decision"):
            let quote = url.path == "/v1/shopping-offer"
            if quote { XCTAssertTrue(data.isEmpty) }
            else { XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"decision":"accept","category":"groceries"}"#) }
            status = 200
            let state = quote ? "pending" : "accepted"
            body = #"{"offerId":"00000000-0000-4000-8000-000000000123","status":"\#(state)","rewardCents":25,"currency":"USD","simulated":true,"expiresAt":"2099-01-01T12:00:00.000Z","terms":{"version":"purchase-category-v1","recipient":"Molterra","purpose":"First-party purchase category research","retentionDays":30,"fields":["purchase_category"]}}"#
        case ("POST", "/v1/sources/square"), ("DELETE", "/v1/sources/square"), ("GET", "/v1/sources/square"):
            let pairing = request.httpMethod == "POST"
            if pairing {
                XCTAssertEqual(fields as? [String: String], ["pass": "sq1_" + String(repeating: "A", count: 70)])
            } else { XCTAssertTrue(data.isEmpty) }
            status = 200
            body = #"{"available":true,"linked":\#(pairing),"offers":[]}"#
        case ("GET", "/v1/local-history"):
            XCTAssertTrue(data.isEmpty)
            status = 200
            body = #"{"scope":"\#(Data(repeating: 1, count: 32).base64EncodedString())"}"#
        case ("PUT", "/v1/sources/square/alerts"):
            XCTAssertEqual(fields?["consent"] as? String, "checkout-alerts-v1")
            XCTAssertEqual(fields?["device"] as? String, String(repeating: "0f", count: 32))
            XCTAssertEqual(fields?.count, 3)
            status = 204
            body = ""
        case ("DELETE", "/v1/sources/square/alerts"):
            XCTAssertTrue(data.isEmpty)
            status = 204
            body = ""
        case ("GET", "/v1/credits"):
            status = 200
            body = #"{"balanceCents":25,"currency":"USD","simulated":true,"credits":[{"offerId":"00000000-0000-4000-8000-000000000123","amountCents":25,"recordedAt":"2026-12-26T14:25:01.000Z"}]}"#
        case ("GET", "/v1/account"):
            status = 200
            body = #"{"account":null,"accountTerms":{"version":"account-v1","notice":"Save your setup?"}}"#
        case ("PUT", "/v1/account"):
            XCTAssertEqual(fields?["acceptAccountStorage"] as? Bool, true)
            XCTAssertEqual(fields?["areas"] as? [String], ["assistants"])
            XCTAssertEqual(fields?["birthDate"] as? String, "1990-04-23")
            XCTAssertNil(fields?["email"])
            XCTAssertNil(fields?["assistants"])
            XCTAssertNil(fields?["location"])
            XCTAssertNil(fields?["notifications"])
            status = 200
            if fields?["savedAt"] != nil { status = 409 }
            var receipt = fields!
            receipt["savedAt"] = "2026-12-26T15:00:00.123456Z"
            body = String(decoding: try! JSONSerialization.data(withJSONObject: ["account": receipt]), as: UTF8.self)
        case ("DELETE", "/v1/account"), ("DELETE", "/v1/session"): status = 204; body = ""
        default: XCTFail("Unexpected request"); status = 404
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class AccountAPITests: XCTestCase {
    func testBirthdayStaysACivilDateAfterTravel() throws {
        var answers = Onboarding()
        var east = Calendar(identifier: .gregorian)
        east.timeZone = TimeZone(secondsFromGMT: 14 * 3600)!
        XCTAssertEqual(answers.setBirth(month: "1", day: "1", year: "1991", now: Date(), calendar: east), .adult)
        XCTAssertTrue(answers.setHome(state: "CA", zip: "90210"))
        let setup = try AccountSetup(first: "Pat", last: "Lee", answers: answers)
        XCTAssertEqual(setup.birthDate, "1991-01-01")
        XCTAssertTrue(answers.receipt().contains { $0.value == "01/01/1991 · 18 or over" })
    }

    func testNoInsecureOrAmbiguousOrigins() {
        for origin in ["", "http://example.com", "https://a@b.com", "https://example.com/path", "https://example.com?q"] {
            XCTAssertThrowsError(try AccountAPI(origin: origin))
        }
    }

    func testShoppingUsesOnlyAnApprovedCategoryAndRejectsInvalidQuotes() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAPI.self]
        let api = try AccountAPI(origin: "https://consumer.invalid", transport: URLSession(configuration: config))
        let token = try await api.signIn(.apple, proof: "apple-proof", nonce: UUID().uuidString.lowercased())
        let scope = try await api.localHistoryScope(token: token)
        XCTAssertEqual(scope.count, 32)
        try await api.setCheckoutAlerts(Data(repeating: 15, count: 32), token: token)
        try await api.setCheckoutAlerts(nil, token: token)
        let offer = try await api.shoppingOffer(token: token)
        try await api.share(.groceries, offer: offer, token: token)
        let ledger = try await api.ledger(token: token)
        XCTAssertEqual(ledger.balanceCents, 25)
        XCTAssertEqual(ledger.credits.map(\.offerId), [offer.offerId])
        XCTAssertThrowsError(try offer.check(at: offer.expiresAt))
        let altered = ShoppingOffer(offerId: offer.offerId, status: "pending", rewardCents: 25, currency: "USD",
                                    simulated: true, expiresAt: offer.expiresAt, terms: .init(
                                        version: "purchase-category-v1", recipient: "Another recipient",
                                        purpose: offer.terms.purpose, retentionDays: 30, fields: ["purchase_category"]))
        XCTAssertThrowsError(try altered.check(at: Date()))
        XCTAssertFalse(offer.confirms(offer))
    }

    func testStorePassAndRefreshOnlySendThePassOnPair() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAPI.self]
        let api = try AccountAPI(origin: "https://consumer.example", transport: URLSession(configuration: config))
        let token = "mcs_test"
        let state = try await api.checkout(.refresh, token: token)
        XCTAssertFalse(state.linked)
        do {
            _ = try await api.checkout(.connect("not a store pass"), token: token)
            XCTFail("Unexpected pass accepted")
        } catch AccountError.invalid {}
        let linked = try await api.checkout(.connect("sq1_" + String(repeating: "A", count: 70)), token: token)
        XCTAssertTrue(linked.linked)
        let disconnected = try await api.checkout(.disconnect, token: token)
        XCTAssertFalse(disconnected.linked)
    }

    func testReturningProfileDoesNotDependOnStoringAnEmail() throws {
        var answers = Onboarding()
        XCTAssertEqual(answers.step(after: .home), .picture)
        XCTAssertTrue(answers.setHome(state: "MO", zip: "63130"))
        XCTAssertEqual(answers.setBirth(month: "04", day: "23", year: "1990", now: Date()), .adult)
        let profile = try AccountSetup(first: "Pat", last: "Lee", answers: answers)
        let resumed = try profile.restored(for: .returning)
        XCTAssertEqual(resumed.signIn, .returning)
        XCTAssertEqual(resumed.name, "Pat Lee")
        XCTAssertEqual(resumed.notifications, .notAsked)
        XCTAssertEqual(resumed.location, .notAsked)
    }

    func testReceiptAccessBelongsToOneAccountAndCanBeRevoked() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Private example receipts", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scope = Data(repeating: 1, count: 32)
        let first = try FolderAccess(directory: root, scope: scope)
        try first.remember(folder)
        let reopened = try FolderAccess(directory: root, scope: scope)
        XCTAssertEqual(try reopened.restore()?.resolvingSymlinksInPath().path, folder.resolvingSymlinksInPath().path)
        XCTAssertNil(try FolderAccess(directory: root, scope: Data(repeating: 2, count: 32)).restore())
        XCTAssertThrowsError(try FolderAccess(directory: root, scope: Data()))
        try first.forget()
        XCTAssertNil(try reopened.restore())
    }

    func testReceiptFolderRefreshAndReviewStayLocal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("Receipts")
        let nested = folder.appendingPathComponent("Nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside.txt")
        try Data("Milk".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.txt"), withDestinationURL: outside)
        try Data("Dining".utf8).write(to: nested.appendingPathComponent("dinner.txt"))
        try Data("Coffee".utf8).write(to: folder.appendingPathComponent("other.json"))
        let ride = Data("Uber trip receipt".utf8)
        try ride.write(to: folder.appendingPathComponent("one.txt"))
        try ride.write(to: folder.appendingPathComponent("copy.txt"))
        let first = try await ReceiptFolder.scan(folder, previous: [], reviewed: [])
        XCTAssertEqual(first.receipts.map(\.choices), [[.transport]])
        try Data("Apples and bread".utf8).write(to: folder.appendingPathComponent("two.txt"))
        let next = try await ReceiptFolder.scan(folder, previous: first.receipts, reviewed: Set(first.receipts.map(\.id)))
        XCTAssertEqual(next.receipts.map(\.choices), [[.groceries]])
        XCTAssertFalse(try String(data: JSONEncoder().encode(next.receipts[0].choices), encoding: .utf8)!.contains("Apples"))
    }

    func testAssistantShortcutRestoresWithoutSendingLocalChoices() throws {
        var answers = Onboarding()
        XCTAssertTrue(answers.setHome(state: "Missouri", zip: "63130"))
        XCTAssertEqual(answers.setBirth(month: "4", day: "23", year: "1990", now: Date()), .adult)
        answers.turnOn(.rides, at: Date())
        var original = try AccountSetup(first: "Pat", last: "Lee", answers: answers)
        original.savedAt = "2026-12-28T00:00:00.000Z"
        var expected = original
        expected.areas = ["assistants", "rides"]
        let updated = original.addingAssistantShortcut().addingAssistantShortcut()
        XCTAssertEqual(updated, expected)
        let restored = try updated.restored(for: .apple)
        XCTAssertEqual(restored.picture, "2 shortcuts added")
        XCTAssertNotNil(restored.areas[.assistants])
        XCTAssertTrue(restored.assistants.isEmpty)
    }

    func testThreeSignInsAndAccountLifecycle() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAPI.self]
        let api = try AccountAPI(origin: "https://consumer.invalid", transport: URLSession(configuration: config))
        for (method, proof) in [(Onboarding.SignIn.apple, "apple-proof"), (.google, "google-proof")] {
            let token = try await api.signIn(method, proof: proof, nonce: UUID().uuidString.lowercased())
            try await api.end(token, erase: false)
        }
        let method = Onboarding.SignIn.email("pat@example.com")
        try await api.requestCode("pat@example.com")
        do {
            _ = try await api.signIn(method, proof: Onboarding.demoCode)
            XCTFail("A demo code must not bypass verification")
        } catch AccountError.rejected {}
        let token = try await api.signIn(method, proof: "123456")
        let response = try await api.account(token)
        XCTAssertNil(response.account)
        XCTAssertEqual(response.accountTerms.notice, "Save your setup?")
        var answers = Onboarding()
        XCTAssertTrue(answers.setHome(state: "Missouri", zip: "63130"))
        XCTAssertEqual(answers.setBirth(month: "4", day: "23", year: "1990", now: Date()), .adult)
        answers.turnOn(.assistants, at: Date())
        answers.toggle(.muse)
        let setup = try AccountSetup(first: "Pat", last: "Lee", answers: answers)
        let saved = try await api.save(setup, token: token)
        XCTAssertNotNil(saved.savedAt)
        do {
            _ = try await api.save(saved, token: token)
            XCTFail("Do not overwrite a newer choice")
        } catch AccountError.conflict {}
        let restored = try setup.restored(for: method)
        XCTAssertEqual(restored.name, "Pat Lee")
        XCTAssertTrue(restored.assistants.isEmpty)
        XCTAssertEqual(restored.picture, "1 shortcut added")
        XCTAssertFalse(restored.receipt(demo: false).first!.value.contains("(demo)"))
        try await api.end(token, erase: true)
    }
}
