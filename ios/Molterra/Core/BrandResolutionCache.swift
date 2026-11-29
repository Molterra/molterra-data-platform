import Foundation

/// APIClient owns this bounded, memory-only cache. Account and workspace are
/// part of every key; renamed meetings or changed attendees cannot reuse a mark.
struct BrandResolutionCache {
    private struct Key: Hashable {
        let user: UUID
        let workspace: UUID
        let title: String
        let attendees: [String]
    }
    private struct Entry { let mark: CompanyMark; let expires: Date }
    private var entries: [Key: Entry] = [:]
    private let capacity: Int
    init(capacity: Int = 256) { self.capacity = max(1, capacity) }

    private func key(_ request: BrandRequest, session: Session) -> Key {
        Key(user: session.user.id, workspace: session.organization.id,
            title: request.title, attendees: request.attendees.sorted())
    }
    mutating func mark(for request: BrandRequest, session: Session, now: Date = Date()) -> CompanyMark? {
        let key = key(request, session: session)
        guard let entry = entries[key] else { return nil }
        guard entry.expires > now else { entries[key] = nil; return nil }
        return entry.mark
    }
    mutating func insert(_ mark: CompanyMark, for request: BrandRequest, session: Session, now: Date = Date()) {
        entries = entries.filter { $0.value.expires > now }
        let key = key(request, session: session)
        if entries[key] == nil, entries.count >= capacity,
           let oldest = entries.min(by: { $0.value.expires < $1.value.expires })?.key { entries[oldest] = nil }
        // Retry unresolved names quickly: new workspace evidence can arrive.
        let lifetime: TimeInterval = BrandIdentity.logoURL(domain: mark.domain) == nil ? 15 : 600
        entries[key] = Entry(mark: mark, expires: now.addingTimeInterval(lifetime))
    }
    mutating func removeAll() { entries.removeAll() }
}
