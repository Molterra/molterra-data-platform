import Foundation

struct LiveInsight: Decodable, Identifiable {
    let title: String
    let quote: String
    let sourceTitle: String?
    let sourceUrl: String
    let provider: String?
    let domain: String?
    let kind: String
    let updatedAt: String?
    let trigger: String
    var id: String { sourceUrl + "\n" + quote }
    var meetingId: UUID? {
        let prefix = "/notes/call/"
        guard sourceUrl.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(sourceUrl.dropFirst(prefix.count)))
    }
    var url: URL? {
        guard let url = URL(string: sourceUrl), url.scheme == "https", url.host != nil, url.user == nil else { return nil }
        return url
    }
}

/// Session-owned budget, never persisted or shared across account changes.
struct InsightBudget {
    private var seen: [String] = []
    private var last: Date?
    mutating func accept(_ insight: LiveInsight, now: Date, requestedAt: Date, recentSpeech: String) -> Bool {
        guard (insight.url != nil || insight.meetingId != nil), (24...420).contains(insight.quote.count),
              insight.trigger.count >= 12, recentSpeech.contains(insight.trigger),
              now.timeIntervalSince(requestedAt) <= 20,
              !seen.contains(insight.id), last.map({ now.timeIntervalSince($0) >= 60 }) ?? true else { return false }
        seen.append(insight.id)
        if seen.count > 256 { seen.removeFirst() }
        last = now
        return true
    }
}

struct ListeningGrant: Decodable {
    let accessToken: String
    let expiresIn: Int
    let keyterms: [String]
}

struct SpeechResult: Decodable {
    struct Channel: Decodable {
        struct Alternative: Decodable { let transcript: String; let confidence: Double }
        let alternatives: [Alternative]
    }
    let type: String
    let isFinal: Bool?
    let channel: Channel?
}
