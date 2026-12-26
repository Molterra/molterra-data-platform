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
        case ("POST", "/v1/session/apple"): XCTAssertEqual(fields?["identityToken"] as? String, "apple-proof")
        case ("POST", "/v1/session/google"): XCTAssertEqual(fields?["idToken"] as? String, "google-proof")
        case ("POST", "/v1/session/email/code"):
            XCTAssertEqual(fields?["email"] as? String, "pat@example.com")
            status = 202
            body = "{}"
        case ("POST", "/v1/session/email"):
            XCTAssertEqual(fields?["email"] as? String, "pat@example.com")
            if fields?["code"] as? String != "123456" { status = 401 }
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

    func testThreeSignInsAndAccountLifecycle() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAPI.self]
        let api = try AccountAPI(origin: "https://consumer.invalid", transport: URLSession(configuration: config))
        for (method, proof) in [(Onboarding.SignIn.apple, "apple-proof"), (.google, "google-proof")] {
            let token = try await api.signIn(method, proof: proof)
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
        answers.confirm(.assistants, share: true, route: "Use Molterra AI chat", assistants: [.muse], at: Date())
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
        XCTAssertEqual(restored.picture, "1 area on")
        XCTAssertFalse(restored.receipt(demo: false).first!.value.contains("(demo)"))
        try await api.end(token, erase: true)
    }
}
