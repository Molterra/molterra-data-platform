import Foundation
import Security

/// One actor owns token rotation. Concurrent reads await the same refresh so
/// the backend's single-use refresh token is never submitted twice.
actor APIClient {
    let baseURL: URL
    private var session: Session?
    private var refreshing: Task<Session, Error>?
    private var clearingSession = false
    private let transport: URLSession
    private var brandCache = BrandResolutionCache()
    private var sessionGeneration = UUID()

    init(baseURL: URL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 180
        config.urlCache = nil
        #if DEBUG
        if UITestSupport.enabled { config.protocolClasses = [FixtureProtocol.self] }
        #endif
        transport = URLSession(configuration: config)
    }

    func restore() throws -> Session? {
        #if DEBUG
        if UITestSupport.enabled { session = UITestSupport.signInPreview ? nil : UITestSupport.session; return session }
        #endif
        if let data = try Keychain.read(account: baseURL.absoluteString) {
            session = try Wire.decoder().decode(Session.self, from: data)
        }
        return session
    }

    func accept(_ data: Data) throws -> Session {
        guard !clearingSession, session == nil else { throw CancellationError() }
        let value = try Wire.decoder().decode(Session.self, from: data)
        try save(value)
        invalidateSessionRequests()
        return value
    }

    private func save(_ value: Session) throws {
        try Keychain.save(Wire.encoder().encode(value), account: baseURL.absoluteString)
        session = value
    }

    func request(_ path: String, method: String = "GET", json: [String: Any]? = nil,
                 bytes: Data? = nil, authenticated: Bool = true) async throws -> Data {
        try await send(path, method: method, json: json, bytes: bytes, generation: authenticated ? sessionGeneration : nil, retry: true)
    }

    func get<T: Decodable>(_ path: String, as type: T.Type = T.self) async throws -> T {
        try Wire.decoder().decode(type, from: await request(path))
    }

    func resolveBrands(_ items: [BrandRequest]) async throws -> [String: CompanyMark] {
        guard !items.isEmpty else { return [:] }
        guard let identity = session, !clearingSession else { throw CancellationError() }
        let generation = sessionGeneration
        var marks: [String: CompanyMark] = [:]
        var missing: [BrandRequest] = []
        for item in items {
            if let mark = brandCache.mark(for: item, session: identity) { marks[item.key] = mark }
            else { missing.append(item) }
        }
        for start in stride(from: 0, to: missing.count, by: 40) {
            try Task.checkCancellation()
            guard generation == sessionGeneration else { throw CancellationError() }
            let batch = BrandBatch(requests: Array(missing[start..<min(start + 40, missing.count)]))
            struct Response: Decodable { let results: [String: CompanyMark] }
            let data = try await request("/api/logos/resolve", method: "POST", json: ["items": batch.payload])
            guard generation == sessionGeneration else { throw CancellationError() }
            let response = try Wire.decoder().decode(Response.self, from: data)
            let resolved = batch.map(response.results)
            for item in batch.requests {
                if let mark = resolved[item.key] { brandCache.insert(mark, for: item, session: identity) }
            }
            marks.merge(resolved) { _, latest in latest }
        }
        return marks
    }

    private func invalidateSessionRequests() {
        sessionGeneration = UUID()
        brandCache.removeAll()
    }

    private func requireSession(_ generation: UUID) throws {
        guard !clearingSession, sessionGeneration == generation else { throw CancellationError() }
    }

    private func send(_ path: String, method: String, json: [String: Any]?, bytes: Data?, generation: UUID?, retry: Bool) async throws -> Data {
        guard let url = APIQuery.url(base: baseURL, path: path) else {
            throw MobileError.message("The server address is invalid.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let generation {
            try requireSession(generation)
            guard let session else { throw MobileError.http(401, "Sign in again to sync your recordings.") }
            request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let bytes {
            request.httpBody = bytes
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        }
        let tokenUsed = session?.accessToken
        let (data, response) = try await transport.data(for: request)
        if let generation { try requireSession(generation) }
        guard let response = response as? HTTPURLResponse else { throw MobileError.message("The server did not respond.") }
        if response.statusCode == 401, let generation, retry {
            if tokenUsed == session?.accessToken { try await refresh() }
            return try await send(path, method: method, json: json, bytes: bytes, generation: generation, retry: false)
        }
        guard (200..<300).contains(response.statusCode) else {
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw MobileError.http(response.statusCode, body?["error"] as? String ?? "Couldn't reach Molterra (\(response.statusCode)). Try again.")
        }
        return data
    }

    private func refresh() async throws {
        guard !clearingSession else { throw MobileError.http(401, "Please sign in again.") }
        if let refreshing { _ = try await refreshing.value; return }
        guard let old = session else { throw MobileError.http(401, "Please sign in again.") }
        let generation = sessionGeneration
        let task = Task<Session, Error> {
            let data = try await self.send("/auth/refresh", method: "POST", json: ["refresh_token": old.refreshToken], bytes: nil, generation: nil, retry: false)
            let rotated = try Wire.decoder().decode(Session.self, from: data)
            guard generation == self.sessionGeneration, rotated.user.id == old.user.id,
                  rotated.organization.id == old.organization.id else { throw CancellationError() }
            try self.save(rotated)
            return rotated
        }
        refreshing = task
        defer { refreshing = nil }
        _ = try await task.value
    }

    func signOut() async throws {
        guard !clearingSession else { throw CancellationError() }
        clearingSession = true
        defer { clearingSession = false }
        if let refreshing { _ = try? await refreshing.value }
        if let session {
            // Retain the local session if revocation fails; the UI offers retry.
            _ = try await request("/auth/logout", method: "POST", json: ["refresh_token": session.refreshToken], authenticated: false)
        }
        try removeStoredSession()
        session = nil
        invalidateSessionRequests()
    }

    func forgetSession() async throws {
        // Finish any token rotation before erasing the deleted account so an
        // in-flight refresh cannot put its credentials back in the Keychain.
        clearingSession = true
        defer { clearingSession = false }
        if let refreshing { _ = try? await refreshing.value }
        session = nil
        invalidateSessionRequests()
        try removeStoredSession()
    }

    private func removeStoredSession() throws {
        #if DEBUG
        // UI fixtures restore an in-memory session and never create a Keychain
        // item. Unsigned simulator builds cannot exercise real Keychain access.
        if UITestSupport.enabled { return }
        #endif
        try Keychain.delete(account: baseURL.absoluteString)
    }
}

enum Keychain {
    private static func query(account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "co.molterra.ios.session", kSecAttrAccount as String: account]
    }
    static func read(account: String) throws -> Data? {
        var q = query(account: account)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw MobileError.message("Unlock your iPhone to access your account.") }
        return result as? Data
    }
    static func save(_ data: Data, account: String) throws {
        let q = query(account: account)
        let attributes: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(q.merging(attributes) { _, new in new } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw MobileError.message("Your sign-in details couldn’t be saved securely.") }
    }
    static func delete(account: String) throws {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw MobileError.message("Your saved sign-in details couldn’t be removed. Try again.") }
    }
}

extension APIClient: UploadTransport {
    func uploadRequest(_ path: String, method: String, json: [String: Any]?, bytes: Data?) async throws -> Data {
        try await request(path, method: method, json: json, bytes: bytes)
    }
}
