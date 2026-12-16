import Foundation

/// A single synthetic checkout. Destroying this value ends the demo session.
/// The participant service owns real offers, consent and the ledger.
struct SampleStudy {
    static let rewardCents = 25

    static func amount(_ cents: Int) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
    }

    enum Category: String, CaseIterable {
        case groceries = "Groceries", transport = "Transport", dining = "Dining", other = "Other"
    }

    enum Status: Equatable {
        case empty, pending, accepted, declined, expired, withdrawn
    }

    struct Receipt {
        let decidedAt: Date
        let accepted: Bool
        fileprivate var category: Category?

        var retentionEnd: Date { decidedAt.addingTimeInterval(30 * 86_400) }

        // Both sides are derived from the single decision, never incremented on retries.
        var participantCents: Int { accepted ? SampleStudy.rewardCents : 0 }
        var researchCents: Int { -participantCents }
    }

    private var expired = false
    private(set) var linked = false
    private(set) var expiresAt: Date?
    private(set) var receipt: Receipt?

    func status(at now: Date) -> Status {
        if let receipt { return receipt.accepted ? .accepted : .declined }
        guard let expiresAt else { return .empty }
        if expired { return .expired }
        guard linked else { return .withdrawn }
        return now < expiresAt ? .pending : .expired
    }

    mutating func connect(at now: Date) {
        guard expiresAt == nil else { return }
        linked = true
        expiresAt = now.addingTimeInterval(86_400)
    }

    mutating func disconnect() {
        linked = false
    }

    enum Decision {
        case accept(Category)
        case decline
    }

    mutating func decide(_ decision: Decision, at now: Date) {
        purge(at: now)
        guard status(at: now) == .pending else { return }
        switch decision {
        case .accept(let category):
            receipt = Receipt(decidedAt: now, accepted: true, category: category)
        case .decline:
            receipt = Receipt(decidedAt: now, accepted: false, category: nil)
        }
    }

    func category(at now: Date) -> Category? {
        guard let receipt, now < receipt.retentionEnd else { return nil }
        return receipt.category
    }

    mutating func removeCategory() {
        receipt?.category = nil
    }

    mutating func purge(at now: Date) {
        if status(at: now) == .expired { expired = true }
        if let receipt, now >= receipt.retentionEnd { removeCategory() }
    }
}
