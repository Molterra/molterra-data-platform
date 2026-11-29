import Foundation

enum BrandIdentity {
    static let publishableToken = Bundle.main.object(forInfoDictionaryKey: "MolterraLogoDevPublishableKey") as? String ?? ""
    static func logoURL(domain: String?) -> URL? {
        guard let domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), domain.count <= 253,
              domain.contains("."), !domain.hasSuffix(".example"),
              domain.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                  !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                  && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }) else { return nil }
        var parts = URLComponents(string: "https://img.logo.dev")!
        parts.path = "/" + domain
        parts.queryItems = [URLQueryItem(name: "token", value: publishableToken), URLQueryItem(name: "size", value: "128"),
                           URLQueryItem(name: "format", value: "png"), URLQueryItem(name: "fallback", value: "404"),
                           URLQueryItem(name: "retina", value: "true"), URLQueryItem(name: "theme", value: "light")]
        return parts.url
    }
    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace })
        return words.prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
    static func domain(_ preferred: String?, or resolved: String?) -> String? {
        if logoURL(domain: preferred) != nil { return preferred }
        return logoURL(domain: resolved) != nil ? resolved : nil
    }
    static func providerDomain(_ provider: String?) -> String? {
        switch provider?.lowercased() {
        case "zoom": return "zoom.us"
        case "google_meet", "google-meet", "meet": return "meet.google.com"
        case "teams", "microsoft_teams": return "teams.microsoft.com"
        case "gmail", "google_mail": return "gmail.com"
        case "outlook", "microsoft_outlook": return "outlook.com"
        case "drive", "google_drive": return "drive.google.com"
        case "notion": return "notion.so"
        case "slack": return "slack.com"
        case "salesforce": return "salesforce.com"
        case "hubspot": return "hubspot.com"
        default: return nil
        }
    }
}

struct CompanyMark: Decodable { let company: String?; let domain: String? }

/// Keys stay in code; the resolver sees short per-batch aliases only.
struct BrandRequest: Equatable {
    let key: String
    let title: String
    var attendees: [String] = []
}

struct BrandBatch {
    let requests: [BrandRequest]
    var payload: [[String: Any]] {
        requests.enumerated().map { ["key": "M\($0.offset)", "title": $0.element.title, "attendees": $0.element.attendees] }
    }
    func map(_ results: [String: CompanyMark]) -> [String: CompanyMark] {
        var mapped: [String: CompanyMark] = [:]
        for (index, request) in requests.enumerated() {
            if let mark = results["M\(index)"] { mapped[request.key] = mark }
        }
        return mapped
    }

    func retaining(_ marks: [String: CompanyMark], from previous: [BrandRequest]) -> [String: CompanyMark] {
        let old = Dictionary(previous.map { ($0.key, $0) }, uniquingKeysWith: { _, latest in latest })
        let current = Dictionary(requests.map { ($0.key, $0) }, uniquingKeysWith: { _, latest in latest })
        return current.values.reduce(into: [:]) { kept, request in
            if old[request.key] == request { kept[request.key] = marks[request.key] }
        }
    }
}
