import Foundation

struct AccountSetup: Codable, Equatable {
    let terms: String
    let firstName, lastName, birthDate, state, zip: String
    var areas: [String]
    var rewardProgram, preciseLocation, analytics: Bool
    var savedAt: String?

    init(first: String, last: String, answers: Onboarding) throws {
        guard let birth = answers.birth, let home = answers.state, let match = Onboarding.state(matching: home),
              let zip = answers.zip else { throw AccountError.invalid }
        terms = "account-v1"
        firstName = first.trimmingCharacters(in: .whitespacesAndNewlines)
        lastName = last.trimmingCharacters(in: .whitespacesAndNewlines)
        birthDate = String(format: "%04d-%02d-%02d", birth.year ?? 0, birth.month ?? 0, birth.day ?? 0)
        state = match.code
        self.zip = zip
        areas = answers.areas.keys.map(\.rawValue).sorted()
        rewardProgram = answers.rewardProgram
        preciseLocation = answers.preciseLocation
        analytics = answers.analytics
    }

    func addingAssistantShortcut() -> Self {
        var updated = self
        updated.areas = Set(areas).union([Onboarding.LifeArea.assistants.rawValue]).sorted()
        return updated
    }

    func restored(for signIn: Onboarding.SignIn) throws -> Onboarding {
        var answers = Onboarding()
        switch signIn {
        case .returning: answers.markReturning()
        case .apple: answers.choose(.apple)
        case .google: answers.choose(.google)
        case .email(let address): guard answers.signIn(email: address) else { throw AccountError.invalid }
        }
        let date = birthDate.split(separator: "-").map(String.init)
        guard terms == "account-v1", date.count == 3,
              answers.setName(first: firstName, last: lastName),
              answers.setBirth(month: date[1], day: date[2], year: date[0], now: Date()) == .adult,
              answers.setHome(state: state, zip: zip) else { throw AccountError.invalid }
        for key in areas {
            guard let area = Onboarding.LifeArea(rawValue: key) else { throw AccountError.invalid }
            answers.turnOn(area, at: Date())
        }
        answers.rewardProgram = rewardProgram
        answers.preciseLocation = preciseLocation
        answers.analytics = analytics
        return answers
    }
}

enum AccountError: LocalizedError {
    case configuration, invalid, rejected, unavailable, expired, conflict, offerClosed

    var errorDescription: String? {
        switch self {
        case .offerClosed: return "This offer is no longer available. Request a new one to continue."
        case .configuration: return "Sign-in isn’t set up for this build."
        case .invalid: return "Check your details and try again."
        case .rejected: return "That sign-in didn’t work. Try again or request a new code."
        case .unavailable: return "Molterra couldn’t connect. Please try again."
        case .expired: return "Your session ended. Sign in again."
        case .conflict: return "Setup changed elsewhere. Your edits weren’t saved. Sign in again to load the latest choices."
        }
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct AccountAPI {
    struct Session: Decodable { let token: String }
    struct Terms: Decodable { let version, notice: String }
    struct Response: Decodable { let account: AccountSetup?; let accountTerms: Terms }
    private struct Saved: Decodable { let account: AccountSetup }
    private let origin: URL
    private let transport: URLSession

    init(origin: String, transport: URLSession = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)) throws {
        guard let url = URL(string: origin), let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, url.path.isEmpty || url.path == "/" else { throw AccountError.configuration }
        var secure = url.scheme == "https"
        #if DEBUG
        if url.scheme == "http" && host == "127.0.0.1" { secure = true }
        #endif
        guard secure else { throw AccountError.configuration }
        self.origin = url
        self.transport = transport
    }

    private func call(_ method: String, _ path: String, token: String? = nil, data: Data? = nil, status: Int, deviceFingerprint: String? = nil) async throws -> Data {
        var request = URLRequest(url: origin.appendingPathComponent("v1/" + path), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = data
        if let deviceFingerprint { request.setValue(deviceFingerprint, forHTTPHeaderField: "X-Checkout-Device") }
        request.httpShouldHandleCookies = false
        if data != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (bytes, response) = try await transport.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case status: return bytes
        case 400: throw AccountError.invalid
        case 401: throw token == nil ? AccountError.rejected : AccountError.expired
        case 404: throw AccountError.configuration
        case 409: throw AccountError.conflict
        case 410: throw AccountError.offerClosed
        default: throw AccountError.unavailable
        }
    }

    func requestCode(_ email: String) async throws {
        _ = try await call("POST", "session/email/code", data: JSONEncoder().encode(["email": email]), status: 202)
    }

    func signIn(_ method: Onboarding.SignIn, proof: String, nonce: String? = nil) async throws -> String {
        let path: String, body: [String: String]
        switch method {
        case .returning: throw AccountError.invalid
        case .apple:
            guard let nonce, UUID(uuidString: nonce) != nil else { throw AccountError.invalid }
            path = "apple"; body = ["identityToken": proof, "nonce": nonce]
        case .google: path = "google"; body = ["idToken": proof]
        case .email(let email): path = "email"; body = ["email": email, "code": proof]
        }
        let result = try await call("POST", "session/" + path, data: JSONEncoder().encode(body), status: 201)
        let token = try JSONDecoder().decode(Session.self, from: result).token
        guard token.hasPrefix("mcs_"), token.count == 47 else { throw AccountError.unavailable }
        return token
    }

    func account(_ token: String) async throws -> Response {
        let bytes = try await call("GET", "account", token: token, status: 200)
        let result = try JSONDecoder().decode(Response.self, from: bytes)
        guard result.accountTerms.version == "account-v1", !result.accountTerms.notice.isEmpty else { throw AccountError.invalid }
        return result
    }

    func save(_ setup: AccountSetup, token: String) async throws -> AccountSetup {
        let data = try JSONEncoder().encode(setup)
        guard var body = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AccountError.invalid }
        body["acceptAccountStorage"] = true
        let bytes = try await call("PUT", "account", token: token, data: JSONSerialization.data(withJSONObject: body), status: 200)
        let saved = try JSONDecoder().decode(Saved.self, from: bytes).account
        guard saved.savedAt != nil else { throw AccountError.unavailable }
        return saved
    }

    private func decodeStudy<T: Decodable>(_ type: T.Type, from bytes: Data) throws -> T {
        let decoder = JSONDecoder()
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            guard let date = format.date(from: value) else { throw AccountError.invalid }
            return date
        }
        return try decoder.decode(type, from: bytes)
    }

    struct Ledger: Decodable {
        struct Credit: Decodable {
            let offerId: UUID
            let amountCents: Int
            let recordedAt: Date
        }
        let balanceCents: Int
        let simulated: Bool
        let currency: String
        let credits: [Credit]
    }

    struct Checkout: Decodable {
        let available, linked: Bool
        let offers: [ShoppingOffer]
        let alerts: Bool?
        let pushAvailable, thisPhone: Bool?
    }

    enum CheckoutAction {
        case refresh, connect(String), disconnect
    }

    func checkout(_ action: CheckoutAction, token: String, fingerprint: String? = nil) async throws -> Checkout {
        let method: String
        var body: Data?
        switch action {
        case .refresh: method = "GET"
        case .connect(let pass):
            guard pass.utf8.count == 74, pass.range(of: #"^sq1_[a-zA-Z0-9_-]{70}$"#, options: .regularExpression) != nil else {
                throw AccountError.invalid
            }
            method = "POST"
            body = try JSONEncoder().encode(["pass": pass])
        case .disconnect: method = "DELETE"
        }
        let data = try await call(method, "sources/square", token: token, data: body, status: 200, deviceFingerprint: fingerprint)
        let result = try decodeStudy(Checkout.self, from: data)
        let now = Date()
        for offer in result.offers where offer.expiresAt > now { try offer.check(at: now) }
        return Checkout(available: result.available, linked: result.linked, offers: result.offers.filter { $0.expiresAt > now }, alerts: result.alerts,
                        pushAvailable: result.pushAvailable, thisPhone: result.thisPhone)
    }

    func setCheckoutAlerts(_ device: Data?, token: String, deviceFingerprint: String? = nil) async throws {
        let endpoint = "sources/square/alerts"
        guard let device else {
            _ = try await call("DELETE", endpoint, token: token, status: 204, deviceFingerprint: deviceFingerprint)
            return
        }
        guard (16...92).contains(device.count) else { throw AccountError.invalid }
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        let hex = device.map { String(format: "%02x", $0) }.joined()
        let body = Data(#"{"consent":"checkout-alerts-v1","environment":"\#(environment)","device":"\#(hex)"}"#.utf8)
        _ = try await call("PUT", endpoint, token: token, data: body, status: 204)
    }

    func openCheckout(_ id: UUID, token: String) async throws -> ShoppingOffer {
        let bytes = try await call("GET", "offers/" + id.uuidString.lowercased(), token: token, status: 200)
        let result = try decodeStudy(ShoppingOffer.self, from: bytes)
        guard result.id == id else { throw AccountError.invalid }
        try result.check(at: Date())
        return result
    }

    func decline(_ offer: ShoppingOffer, token: String) async throws {
        try offer.check(at: Date())
        let path = "offers/" + offer.offerId.uuidString.lowercased() + "/decision"
        let body = Data(#"{"decision":"decline"}"#.utf8)
        let response = try await call("POST", path, token: token, data: body, status: 200)
        let result = try decodeStudy(ShoppingOffer.self, from: response)
        guard result.status == "declined", result.offerId == offer.offerId else { throw AccountError.unavailable }
    }

    func localHistoryScope(token: String) async throws -> Data {
        struct Scope: Decodable { let scope: Data }
        let bytes = try await call("GET", "local-history", token: token, status: 200)
        let value = try JSONDecoder().decode(Scope.self, from: bytes).scope
        guard value.count == 32 else { throw AccountError.invalid }
        return value
    }

    func ledger(token: String) async throws -> Ledger {
        let bytes = try await call("GET", "credits", token: token, status: 200)
        let ledger = try decodeStudy(Ledger.self, from: bytes)
        guard ledger.simulated, ledger.currency == "USD", ledger.balanceCents >= 0,
              ledger.credits.allSatisfy({ $0.amountCents > 0 }) else { throw AccountError.invalid }
        return ledger
    }

    func shoppingOffer(token: String) async throws -> ShoppingOffer {
        let data = try await call("POST", "shopping-offer", token: token, status: 200)
        let offer = try decodeStudy(ShoppingOffer.self, from: data)
        try offer.check(at: Date())
        return offer
    }

    func share(_ category: PurchaseCategory, offer: ShoppingOffer, token: String) async throws {
        try offer.check(at: Date())
        // The API checks the literal two-key order to reject duplicate fields.
        let body = Data(#"{"decision":"accept","category":"\#(category.rawValue)"}"#.utf8)
        do {
            let path = "offers/" + offer.offerId.uuidString.lowercased() + "/decision"
            let data = try await call("POST", path, token: token, data: body, status: 200)
            guard try decodeStudy(ShoppingOffer.self, from: data).confirms(offer) else { throw AccountError.unavailable }
        } catch AccountError.conflict {
            throw AccountError.offerClosed
        }
    }

    func end(_ token: String, erase: Bool) async throws {
        _ = try await call("DELETE", erase ? "account" : "session", token: token, status: 204)
    }
}
