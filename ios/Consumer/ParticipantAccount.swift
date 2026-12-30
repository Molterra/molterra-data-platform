import AuthenticationServices
import CryptoKit
import GoogleSignIn
import UserNotifications
import SwiftUI
import Security

/// The random local lookup key is removed on logout. A reinstall has no
/// lookup key, and a different service origin cannot read this session.
private struct DeviceSession {
    let origin: String
    private var preference: String { "consumer.login." + origin }

    private func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: preference, kSecAttrAccount as String: id,
         kSecAttrSynchronizable as String: false]
    }

    func save(_ token: String) throws {
        clear()
        let id = UUID().uuidString
        var item = query(id)
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AccountError.unavailable }
        UserDefaults.standard.set(id, forKey: preference)
    }

    func read() -> String? {
        guard let id = UserDefaults.standard.string(forKey: preference) else { return nil }
        var item = query(id)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8), token.hasPrefix("mcs_"), token.count == 47 else { return nil }
        return token
    }

    func clear() {
        guard let id = UserDefaults.standard.string(forKey: preference) else { return }
        UserDefaults.standard.removeObject(forKey: preference)
        SecItemDelete(query(id) as CFDictionary)
    }
}

@MainActor
final class ParticipantAccount: ObservableObject {
    @Published private(set) var busy = false
    @Published var error: String?
    @Published private(set) var notice = ""
    @Published private(set) var profile: AccountSetup?
    let receipts = ReceiptSync()
    private var archiveScope: Data?
    private var historyDirectory: URL? { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first }
    @Published private(set) var history = DecisionHistory() {
        didSet { receipts.savedFiles = Set(history.entries.compactMap(\.fingerprint)) }
    }
    private(set) var historySession = UUID()

    func savePoint(_ draft: DecisionDraft, offer: UUID?, session: UUID) throws {
        guard session == historySession else { throw AccountError.expired }
        try history.add(draft, offer: offer, at: Date())
    }

    func saveAnswer(_ answer: DeviceAnswer, session: UUID) throws {
        guard session == historySession else { throw AccountError.expired }
        try history.saveAnswer(answer, at: Date())
    }

    func cleanHistory(removing id: UUID? = nil, clear: Bool = false) {
        do {
            if clear { try history.clear() }
            else if let id { try history.remove(id) }
            else { try history.purge(at: Date()) }
        } catch { self.error = "Couldn’t update the history on this iPhone. Please try again." }
    }
    @Published private(set) var checkout: AccountAPI.Checkout?
    @Published private(set) var checkingStore = false
    @Published private(set) var pairing = false
    private var storeRequest = UUID()
    @Published private(set) var storeProblem: String?
    private var token: String?

    func syncStore(_ action: AccountAPI.CheckoutAction = .refresh) async {
        guard !pairing, let api, let session = token else { return }
        if case .refresh = action {
            guard !checkingStore else { return }
        } else {
            // A foreground refresh after a camera permission prompt may still
            // be in flight. The user's pairing action takes precedence.
            pairing = true
        }
        let request = UUID()
        storeRequest = request
        checkingStore = true
        defer {
            if session == token && request == storeRequest {
                checkingStore = false
                pairing = false
            }
        }
        storeProblem = nil
        do {
            let result = try await api.checkout(action, token: session, fingerprint: ConsumerAlerts.fingerprint)
            guard session == token, request == storeRequest else { return }
            let previous = Set(checkout?.offers.map(\.id) ?? [])
            checkout = result
            if case .disconnect = action { await ConsumerAlerts.stopPush() }
            if result.linked, (result.alerts != true || result.thisPhone != true), let offer = result.offers.first(where: { !previous.contains($0.id) }) {
                _ = await AssistantReminders.purchases.send(offer: offer)
            }
        } catch {
            guard session == token, request == storeRequest, !Task.isCancelled else { return }
            switch error {
            case AccountError.expired: storeProblem = AccountError.expired.localizedDescription
            case AccountError.invalid, AccountError.conflict, AccountError.offerClosed:
                storeProblem = "This pass is invalid, used or expired. Ask the store for a new one."
            default: storeProblem = "Couldn’t check the store connection. Refresh to check its status."
            }
        }
    }

    func openCheckout(_ id: UUID) async throws -> ShoppingOffer {
        guard let api, let session = token else { throw AccountError.expired }
        let offer = try await api.openCheckout(id, token: session)
        guard session == token else { throw CancellationError() }
        return offer
    }

    func changeCheckoutAlerts(enabled: Bool) async throws {
        guard let api, let session = token else { throw AccountError.expired }
        let device = enabled ? try await ConsumerAlerts.register() : nil
        guard session == token else { throw CancellationError() }
        try await api.setCheckoutAlerts(device, token: session)
        guard session == token else { throw CancellationError() }
        if let device { ConsumerAlerts.remember(device) }
        else { await ConsumerAlerts.stopPush() }
        guard session == token else { return }
        storeRequest = UUID()
        checkingStore = false
        await syncStore()
    }

    func decline(_ offer: ShoppingOffer) async throws {
        if demo { return }
        guard let api, let token else { throw AccountError.expired }
        try await api.decline(offer, token: token)
        await syncStore()
    }

    private let api: AccountAPI?
    private let deviceSession: DeviceSession
    @Published private(set) var remembered = false

    func remember(_ on: Bool) {
        guard !demo, profile != nil, let token else { return }
        if on {
            do { try deviceSession.save(token) }
            catch {
                remembered = false
                self.error = "Couldn’t keep you signed in. Your account setup is saved."
                return
            }
        } else { deviceSession.clear() }
        remembered = on
    }

    func resume() async -> Onboarding? {
        guard !demo, !busy, token == nil, let api, let session = deviceSession.read() else { return nil }
        busy = true
        defer { busy = false }
        do {
            let response = try await api.account(session)
            guard let saved = response.account else { releaseSession(); return nil }
            let answers = try saved.restored(for: .returning)
            await activate(api, session, response)
            remembered = true
            return answers
        } catch {
            if case AccountError.expired = error { releaseSession() }
            return nil
        }
    }

    let demo: Bool

    init() {
        var origin = Bundle.main.object(forInfoDictionaryKey: "ConsumerAPIOrigin") as? String ?? ""
        #if DEBUG
        demo = ProcessInfo.processInfo.arguments.contains("--offline-study")
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--local-consumer") { origin = "http://127.0.0.1:4319" }
        #endif
        #else
        demo = false
        #endif
        api = try? AccountAPI(origin: origin)
        deviceSession = DeviceSession(origin: origin)
        if demo { NearbyReminder.shared.bind(to: Data("offline study".utf8)) }
    }

    func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do { try await operation() }
            catch is CancellationError {}
            catch let failure as AccountError { error = failure.localizedDescription }
            catch { self.error = AccountError.unavailable.localizedDescription }
        }
    }

    func requestCode(_ email: String) async throws {
        guard let api else { throw AccountError.configuration }
        try await api.requestCode(email)
    }

    func signIn(_ method: Onboarding.SignIn, proof: String? = nil) async throws -> Onboarding? {
        guard let api else { throw AccountError.configuration }
        let credential: String
        var nonce: String?
        switch method {
        case .returning: throw AccountError.invalid
        case .apple:
            let challenge = UUID().uuidString.lowercased()
            nonce = challenge
            credential = try await AppleSheet().present(nonce: challenge)
        case .google: credential = try await google()
        case .email:
            guard let proof else { throw AccountError.invalid }
            credential = proof
        }
        let session = try await api.signIn(method, proof: credential, nonce: nonce)
        do {
            let response = try await api.account(session)
            let restored = try response.account?.restored(for: method)
            deviceSession.clear()
            await activate(api, session, response)
            return restored
        } catch {
            try? await api.end(session, erase: false)
            throw error
        }
    }

    private func activate(_ api: AccountAPI, _ session: String, _ response: AccountAPI.Response) async {
        historySession = UUID()
        history = DecisionHistory()
        archiveScope = try? await api.localHistoryScope(token: session)
        NearbyReminder.shared.bind(to: archiveScope)
        if let scope = archiveScope, let directory = historyDirectory,
           let restoredHistory = try? DecisionHistory(directory: directory, scope: scope, now: Date()) {
            history = restoredHistory
        }
        if let scope = archiveScope, let directory = historyDirectory {
            receipts.restore(directory: directory, scope: scope)
        }
        notice = response.accountTerms.notice
        profile = response.account
        token = session
    }

    func save(_ setup: AccountSetup) async throws {
        guard let api, let token else { throw AccountError.expired }
        var update = setup
        update.savedAt = profile?.savedAt
        let result = try await api.save(update, token: token)
        guard self.token == token else { throw CancellationError() }
        profile = result
    }

    func ledger() async throws -> AccountAPI.Ledger {
        guard let api, let token else { throw AccountError.expired }
        let result = try await api.ledger(token: token)
        guard token == self.token else { throw CancellationError() }
        return result
    }

    func shoppingOffer() async throws -> ShoppingOffer {
        if demo { return .sample() }
        guard let api, let token else { throw AccountError.expired }
        return try await api.shoppingOffer(token: token)
    }

    func share(_ category: PurchaseCategory, offer: ShoppingOffer) async throws {
        try offer.check(at: Date())
        if demo { return }
        guard let api, let token else { throw AccountError.expired }
        try await api.share(category, offer: offer, token: token)
        guard self.token == token else { throw CancellationError() }
    }

    func end(erase: Bool) async throws {
        if let token, let api {
            if !erase, let device = ConsumerAlerts.fingerprint {
                do { try await api.setCheckoutAlerts(nil, token: token, deviceFingerprint: device) }
                catch AccountError.expired {}
            }
            if erase && archiveScope == nil { archiveScope = try? await api.localHistoryScope(token: token) }
            do { try await api.end(token, erase: erase) }
            catch AccountError.expired where !erase {}
        } else if erase && !demo {
            throw AccountError.expired
        }
        if erase && !demo {
            do {
                guard let scope = archiveScope, let directory = historyDirectory else { throw AccountError.unavailable }
                let folderDeleted = (try? FolderAccess(directory: directory, scope: scope).forget()) != nil
                try DecisionHistory.eraseArchive(directory: directory, scope: scope)
                guard folderDeleted else { throw AccountError.unavailable }
            } catch {
                self.error = "Account deleted. We couldn’t verify removal of the encrypted file. Remove the app to clear local files."
            }
        }
        AssistantReminders.shared.reset()
        await ConsumerAlerts.stopPush()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        AssistantReminders.purchases.reset()
        releaseSession()
    }

    // An expired session must not consume a tapped checkout. The next sign-in
    // resolves the opaque ID again through the authenticated offer endpoint.
    func releaseSession() {
        if demo { NearbyReminder.shared.cancel() }
        else {
            deviceSession.clear()
            NearbyReminder.shared.signOut()
        }
        remembered = false
        archiveScope = nil
        historySession = UUID()
        history = DecisionHistory()
        AssistantReminders.shared.session = AssistantCheckIns()
        receipts.release()
        checkout = nil
        pairing = false
        checkingStore = false
        storeProblem = nil
        token = nil
        notice = ""
        profile = nil
    }

    private func google() async throws -> String {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "ConsumerGoogleClientID") as? String,
              id.hasSuffix(".apps.googleusercontent.com"),
              let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]],
              let schemes = types.first?["CFBundleURLSchemes"] as? [String],
              schemes.contains(id.split(separator: ".").reversed().joined(separator: ".")),
              let root = keyWindow?.rootViewController else { throw AccountError.configuration }
        let sdk = GIDSignIn.sharedInstance
        sdk.configuration = GIDConfiguration(clientID: id)
        defer { sdk.signOut() }
        do {
            let result = try await sdk.signIn(withPresenting: root)
            guard let token = result.user.idToken?.tokenString else { throw AccountError.rejected }
            return token
        } catch let failure as NSError where failure.code == GIDSignInError.canceled.rawValue {
            throw CancellationError()
        }
    }
}

@MainActor private var keyWindow: UIWindow? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .first(where: { $0.activationState == .foregroundActive })?.keyWindow
}

@MainActor
private final class AppleSheet: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var result: CheckedContinuation<String, Error>?
    private var controller: ASAuthorizationController?
    private var anchor: UIWindow?

    func present(nonce: String) async throws -> String {
        guard let window = keyWindow else { throw AccountError.unavailable }
        anchor = window
        defer { controller = nil; anchor = nil }
        return try await withCheckedThrowingContinuation { continuation in
            result = continuation
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
            let controller = ASAuthorizationController(authorizationRequests: [request])
            self.controller = controller
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { anchor! }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        defer { result = nil }
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential, let data = apple.identityToken,
              let jwt = String(data: data, encoding: .utf8) else {
            result?.resume(throwing: AccountError.rejected)
            return
        }
        result?.resume(returning: jwt)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        defer { result = nil }
        if (error as? ASAuthorizationError)?.code == .canceled { result?.resume(throwing: CancellationError()) }
        else { result?.resume(throwing: AccountError.rejected) }
    }
}
