import Foundation

/// Only this closed vocabulary can cross the network. A conversation and a scan
/// live in the sheet that requested them and never become part of AccountSetup.
enum PurchaseCategory: String, CaseIterable, Codable {
    case groceries, dining, transport, other

    var title: String { rawValue.capitalized }

    private var phrases: [String] {
        switch self {
        case .groceries:
            return ["groceries", "grocery", "supermarket", "produce", "milk", "eggs", "bread", "fruit", "vegetables",
                    "whole foods", "trader joe s", "trader joes", "instacart", "aldi", "kroger", "safeway", "publix"]
        case .dining:
            return ["dining", "restaurant", "coffee", "cafe", "takeout", "take out", "breakfast", "lunch", "dinner",
                    "pizza", "sushi", "starbucks", "chipotle", "doordash", "door dash", "ubereats", "grubhub"]
        case .transport:
            return ["transport", "transportation", "uber", "lyft", "waymo", "taxi", "rides", "ride", "cab", "flight",
                    "flights", "airfare", "airline", "airlines", "train", "bus", "subway fare", "gas", "gasoline"]
        case .other:
            return ["subscription", "subscriptions", "streaming", "netflix", "spotify", "hulu", "disney", "chatgpt",
                    "claude", "gemini", "clothes", "clothing", "shoes", "electronics", "furniture", "books", "other"]
        }
    }

    static func suggestions(in text: String) -> [Self] {
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let normalized = (" " + words + " ").replacingOccurrences(of: " uber eats ", with: " ubereats ")
        return allCases.filter { category in
            category.phrases.contains { normalized.contains(" " + $0 + " ") }
        }
    }
}

struct ShoppingChat {
    struct Turn: Identifiable {
        let id = UUID()
        let message: String
        let reply: String
    }

    private(set) var turns: [Turn] = []
    private(set) var suggestions: [PurchaseCategory] = []

    mutating func respond(to text: String, scan: Bool = false) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty || scan else { return }
        suggestions = PurchaseCategory.suggestions(in: message)
        let reply: String
        if let only = suggestions.first, suggestions.count == 1 {
            reply = "That sounds like \(only.title). Does that fit? You can change it below."
        } else if suggestions.isEmpty {
            reply = "What do you usually buy there? Try “coffee” or “groceries”, or pick a category below."
        } else {
            reply = "I found \(suggestions.map(\.title).formatted(.list(type: .and))). Which one would you like to share first?"
        }
        turns.append(Turn(message: scan ? "Scanned a picture" : message, reply: reply))
    }
}

/// Validate the exact research contract before displaying it or sending a decision.
struct ShoppingOffer: Decodable, Equatable, Identifiable {
    var id: UUID { offerId }
    struct Terms: Decodable, Equatable {
        let version, recipient, purpose: String
        let retentionDays: Int
        let fields: [String]
    }

    let offerId: UUID
    let status: String
    let rewardCents: Int
    let currency: String
    let simulated: Bool
    let expiresAt: Date
    let terms: Terms

    static let pilot = Terms(version: "purchase-category-v1", recipient: "Molterra",
                             purpose: "First-party purchase category research", retentionDays: 30,
                             fields: ["purchase_category"])

    static func sample() -> ShoppingOffer {
        ShoppingOffer(offerId: UUID(), status: "pending", rewardCents: SampleStudy.rewardCents,
                      currency: "USD", simulated: true, expiresAt: Date().addingTimeInterval(86400), terms: pilot)
    }

    func check(at now: Date) throws {
        guard terms == Self.pilot, simulated, currency == "USD", rewardCents == SampleStudy.rewardCents,
              status == "pending" else { throw AccountError.invalid }
        guard expiresAt > now else { throw AccountError.offerClosed }
    }

    func confirms(_ offer: ShoppingOffer) -> Bool {
        status == "accepted" && offerId == offer.offerId && terms == offer.terms && simulated &&
            currency == offer.currency && rewardCents == offer.rewardCents && expiresAt == offer.expiresAt
    }
}
