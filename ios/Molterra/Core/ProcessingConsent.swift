import Foundation

/// Device-local permission belongs to one account, workspace and backend.
/// The version changes when the disclosed processing changes materially.
struct ProcessingConsent {
    let defaults: UserDefaults
    private func accountPrefix(userID: UUID, server: URL) -> String {
        "aiProcessingConsent.v1/\(server.absoluteString)/\(userID.uuidString)/"
    }
    private func key(_ session: Session, server: URL) -> String {
        accountPrefix(userID: session.user.id, server: server) + session.organization.id.uuidString
    }
    func allows(_ session: Session, server: URL) -> Bool {
        defaults.bool(forKey: key(session, server: server))
    }
    func set(_ allowed: Bool, for session: Session, server: URL) {
        defaults.set(allowed, forKey: key(session, server: server))
    }
    func removeAccount(userID: UUID, server: URL) {
        let prefix = accountPrefix(userID: userID, server: server)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
