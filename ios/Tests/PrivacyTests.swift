import XCTest
@testable import MolterraMobileCore

final class PrivacyTests: XCTestCase {
    func testProcessingPermissionIsExplicitAndScopedToAccountWorkspaceAndBackend() throws {
        let suite = "MolterraConsentTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let permission = ProcessingConsent(defaults: defaults)
        let server = URL(string: "https://api.example.com")!
        let otherServer = URL(string: "https://other.example.com")!
        let user = UUID(), org = UUID()
        func session(_ userID: UUID, _ orgID: UUID) -> Session {
            Session(accessToken: "test", refreshToken: "test", user: Account(id: userID, email: "fixture@example.com", fullName: nil), organization: Workspace(id: orgID, name: "Fixture"), role: "member")
        }
        let first = session(user, org), anotherWorkspace = session(user, UUID()), anotherUser = session(UUID(), org)
        defaults.set(true, forKey: "recordingConsent.v2") // gitleaks:allow — literal legacy preference name, not a credential
        XCTAssertFalse(permission.allows(first, server: server), "Old device-wide consent cannot authorize named AI processing.")
        permission.set(true, for: first, server: server)
        XCTAssertTrue(ProcessingConsent(defaults: defaults).allows(first, server: server))
        XCTAssertFalse(permission.allows(anotherUser, server: server))
        XCTAssertFalse(permission.allows(anotherWorkspace, server: server))
        XCTAssertFalse(permission.allows(first, server: otherServer))
        permission.set(false, for: first, server: server)
        XCTAssertFalse(permission.allows(first, server: server))
        for account in [first, anotherWorkspace, anotherUser] { permission.set(true, for: account, server: server) }
        permission.set(true, for: first, server: otherServer)
        permission.removeAccount(userID: user, server: server)
        XCTAssertFalse(permission.allows(first, server: server))
        XCTAssertFalse(permission.allows(anotherWorkspace, server: server))
        XCTAssertTrue(permission.allows(anotherUser, server: server))
        XCTAssertTrue(permission.allows(first, server: otherServer))
    }
}
