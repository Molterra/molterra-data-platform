import Foundation

struct Counterpart: Decodable { let name: String?; let domain: String? }

struct CallPage: Decodable { let rows: [CallRow]; let cursor: String? }
struct CallRow: Decodable, Identifiable {
    let sessionId: UUID
    let headline: String
    let tldr: String?
    let occurredAt: Date?
    let durationMin: Int?
    let status: String
    let uploaded: Bool
    let counterpart: Counterpart?
    let channel: String?
    let attendees: [String]?
    var id: UUID { sessionId }
}
struct CallNote: Decodable {
    let counterpart: Counterpart?
    let channel: String?
    let headline: String
    let tldr: String?
    let status: String
    let sections: [NoteSection]
    let callouts: [NoteCallout]
    let leftOpen: [OpenItem]
    let sources: [NoteSource]
    let attendees: [String]
}
struct NoteSection: Decodable { let title: String; let bullets: [NoteBullet] }
struct NoteBullet: Decodable { let text: String; let atMs: Int?; let cite: String? }
struct NoteCallout: Decodable { let lead: String; let text: String }
struct OpenItem: Decodable { let text: String; let atMs: Int? }
struct NoteSource: Decodable { let tool: String?; let channel: String?; let label: String; let locator: String?; let lines: [SourceLine]; let url: String? }
struct SourceLine: Decodable { let head: String?; let body: String; let hot: Bool }
struct MemoryPage: Decodable { let rows: [MemoryRow] }
struct MemoryRow: Decodable, Identifiable {
    let entityId: UUID
    let name: String
    let kind: String
    let domain: String?
    let relation: String?
    let meetings: Int
    let threads: Int
    var id: UUID { entityId }
}
struct MemoryNote: Decodable {
    let kind: String?
    let domain: String?
    let orgName: String?
    let orgDomain: String?
    let name: String
    let relation: String?
    let stands: String?
    let people: [MemoryPerson]
    let facts: [MemoryFact]
    let decisions: [MemoryFact]
    let meetings: [MemoryMeeting]
}
struct MemoryPerson: Decodable { let name: String; let roleTag: String? }
struct MemoryFact: Decodable { let text: String; let cite: String?; let at: Date? }
struct MemoryMeeting: Decodable {
    let sessionId: UUID?
    let gist: String
    let occurredAt: Date?
    let url: String?
}

enum APIQuery {
    static func url(base: URL, path: String) -> URL? {
        guard path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        // Only normalize the HTTP request. The configured URL also identifies
        // existing sessions, recording sidecars and device-local consent.
        var prefix = base.absoluteString
        while prefix.hasSuffix("/") { prefix.removeLast() }
        return URL(string: prefix + path)
    }

    static func path(_ path: String, items: [String: String?]) -> String {
        var components = URLComponents()
        components.path = path
        components.queryItems = items.sorted { $0.key < $1.key }.compactMap { key, value in
            guard let value, !value.isEmpty else { return nil }
            return URLQueryItem(name: key, value: value)
        }
        return components.string ?? path
    }
    static func safeLink(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}
