import CryptoKit
import Foundation

// Private vocabulary for the participant's phone. A study receives only the
// independently reviewed PurchaseCategory. Never encode the original input.
enum DecisionTopic: String, Codable, CaseIterable {
    case hotels = "Hotels", travel = "Travel", rides = "Rides", food = "Dining", groceries = "Groceries"
    case shopping = "Shopping", subscriptions = "Subscriptions", activities = "Activities", other = "Other"

    var category: PurchaseCategory {
        switch self {
        case .food: return .dining
        case .groceries: return .groceries
        case .rides, .travel: return .transport
        default: return .other
        }
    }

    var icon: String {
        switch self {
        case .hotels: return "bed.double.fill"
        case .travel: return "airplane"
        case .rides: return "car.fill"
        case .food: return "fork.knife"
        case .groceries: return "basket.fill"
        case .shopping: return "bag.fill"
        case .subscriptions: return "repeat"
        case .activities: return "ticket.fill"
        case .other: return "ellipsis.circle"
        }
    }

    var keywords: [String] {
        switch self {
        case .hotels: return ["hotel", "hotels", "resort", "marriott", "hilton", "airbnb", "lodging", "where to stay", "check in date"]
        case .travel: return ["train", "airline", "airlines", "airfare", "flight", "flights", "boarding pass"]
        case .rides: return ["uber", "lyft", "waymo", "taxi", "ride", "rides"]
        case .food: return ["uber eats", "restaurant", "coffee", "pizza", "doordash", "dinner", "takeout", "starbucks"]
        case .groceries: return ["groceries", "grocery", "whole foods", "instacart", "supermarket"]
        case .shopping: return ["headphones", "shoes", "clothing", "laptop", "sneakers", "amazon", "electronics"]
        case .subscriptions: return ["renewal", "subscription", "netflix", "spotify", "monthly plan"]
        case .activities: return ["tickets", "concert", "cinema", "theater", "festival"]
        case .other: return []
        }
    }
}

enum DecisionSource: String, Codable, CaseIterable {
    case chatGPT = "ChatGPT", gemini = "Gemini", claude = "Claude", siri = "Siri"
    case message = "Messages", wallet = "Wallet", shoppingApp = "Shopping app"
    case appleModel = "Apple on-device model"
    case search = "Search", social = "Social media", email = "Email", notification = "Notification"
    case receipt = "Receipt", store = "In store", personal = "My note", other = "Other"

    static var editable: [Self] { allCases.filter { $0 != .appleModel } }

    // Older clients decode the entire history as an array of closed enums.
    // Keep the original wire vocabulary intact when adding more precise labels.
    var originalSource: Self {
        switch self {
        case .message, .wallet, .shoppingApp, .appleModel: return .other
        default: return self
        }
    }

    var attribution: String? {
        switch self {
        case .appleModel: return "Answer received in Molterra"
        case .chatGPT, .gemini, .claude, .siri: return "Reported by you"
        default: return nil
        }
    }
}

struct DecisionDraft: Equatable {
    enum Step: String, Codable, CaseIterable { case research = "Research", purchase = "Purchase" }
    var topic: DecisionTopic?
    var source: DecisionSource = .personal
    var step: Step?
    var related: UUID?
    var fingerprint: Data?

    static func suggest(_ text: String, fingerprint: Data? = nil) -> Self {
        let words = text.prefix(32_768).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let normalized = " " + words + " "
        func has(_ phrase: String) -> Bool { normalized.contains(" " + phrase + " ") }
        var result = Self(fingerprint: fingerprint)
        let candidates = DecisionTopic.allCases.filter { $0.keywords.contains(where: has) }
        if candidates.count == 1 { result.topic = candidates.first }
        if candidates.isEmpty {
            let categories = PurchaseCategory.suggestions(in: words)
            if categories.count == 1 {
                switch categories.first {
                case .groceries: result.topic = .groceries
                case .dining: result.topic = .food
                case .transport: result.topic = .travel
                default: break
                }
            }
        }
        if has("uber eats") && Set(candidates) == [.rides, .food] { result.topic = .food }
        if let assistant = [DecisionSource.chatGPT, .gemini, .claude, .siri].first(where: { has($0.rawValue.lowercased()) }) {
            result.source = assistant
        } else if has("inbox") || has("unsubscribe") || has("from") && has("subject") {
            result.source = .email
        } else if has("receipt") {
            result.source = .receipt
        } else {
            result.source = .other
        }
        let research = ["which", "what hotel", "where should", "compare", "recommend", "should i", "looking for"].contains(where: has)
        let confirmation = ["booking confirmed", "reservation confirmed", "booking confirmation", "order confirmed",
                            "payment received", "reservation is confirmed", "booking is confirmed", "i bought", "i booked", "order confirmation"].contains(where: has)
        let reversal = ["cancelled", "canceled", "refund", "refunded", "cancellation", "declined", "pending", "failed"].contains(where: has)
        if !reversal && research != confirmation { result.step = research ? .research : .purchase }
        return result
    }
}

struct DecisionHistory {
    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let saved: Date
        let topic: DecisionTopic
        private let originalSource: DecisionSource
        private let sourceDetail: String?
        var source: DecisionSource {
            guard originalSource == .other, let sourceDetail,
                  let detail = DecisionSource(rawValue: sourceDetail),
                  detail.originalSource == .other else { return originalSource }
            return detail
        }
        let step: DecisionDraft.Step
        var related: UUID?
        let fingerprint: Data?
        let offer: UUID?

        private enum CodingKeys: String, CodingKey {
            case id, saved, topic, originalSource = "source", sourceDetail, step, related, fingerprint, offer
        }

        fileprivate init(id: UUID, saved: Date, topic: DecisionTopic, source: DecisionSource, step: DecisionDraft.Step,
                         related: UUID?, fingerprint: Data?, offer: UUID?) {
            self.id = id
            self.saved = saved
            self.topic = topic
            self.originalSource = source.originalSource
            self.sourceDetail = source.originalSource == source ? nil : source.rawValue
            self.step = step
            self.related = related
            self.fingerprint = fingerprint
            self.offer = offer
        }

        var expiry: Date { saved.addingTimeInterval(30 * 86_400) }
    }

    enum Failure: Error { case duplicate, invalid, stale }

    private(set) var entries: [Entry] = []
    private let archive: Archive?
    var persistent: Bool { archive != nil }

    init() { archive = nil }

    init(directory: URL, scope: Data, now: Date) throws {
        let archive = try Archive(directory: directory, scope: scope)
        self.archive = archive
        entries = try archive.read()
        try purge(at: now)
    }

    static func eraseArchive(directory: URL, scope: Data) throws {
        try Archive(directory: directory, scope: scope).write([])
    }

    func matches(_ topic: DecisionTopic?, at now: Date) -> [Entry] {
        let used = Set(entries.compactMap(\.related))
        return entries.filter {
            $0.step == .research && $0.topic == topic && $0.saved <= now && now < $0.expiry && !used.contains($0.id)
        }
    }

    func validate(_ draft: DecisionDraft, at now: Date) throws {
        guard draft.topic != nil, draft.step != nil, draft.source != .appleModel else { throw Failure.invalid }
        if let fingerprint = draft.fingerprint, entries.contains(where: { $0.fingerprint == fingerprint && $0.expiry > now }) {
            throw Failure.duplicate
        }
        if let link = draft.related {
            guard draft.step == .purchase, matches(draft.topic, at: now).contains(where: { $0.id == link }) else {
                throw Failure.stale
            }
        }
    }

    mutating func add(_ draft: DecisionDraft, offer: UUID? = nil, at now: Date) throws {
        try purge(at: now)
        try validate(draft, at: now)
        guard let topic = draft.topic, let step = draft.step else { throw Failure.invalid }
        if let offer {
            guard step == .purchase, !entries.contains(where: { $0.offer == offer }) else { throw Failure.duplicate }
        }
        let point = Entry(id: UUID(), saved: now, topic: topic, source: draft.source, step: step,
                          related: draft.related, fingerprint: draft.fingerprint, offer: offer)
        try replace([point] + entries)
    }

    // This path requires the result of our own model call. No conversation,
    // reward, or claim of influence accompanies the saved research step.
    mutating func saveAnswer(_ answer: DeviceAnswer, at now: Date) throws {
        try purge(at: now)
        guard !entries.contains(where: { $0.id == answer.id }) else { throw Failure.duplicate }
        let point = Entry(id: answer.id, saved: now, topic: answer.topic, source: .appleModel,
                          step: .research, related: nil, fingerprint: nil, offer: nil)
        try replace([point] + entries)
    }

    mutating func purge(at now: Date) throws {
        let kept = entries.filter { now < $0.expiry }
        if kept.count != entries.count { try replace(kept) }
    }

    mutating func remove(_ id: UUID) throws { try replace(entries.filter { $0.id != id }) }
    mutating func clear() throws { try replace([]) }

    private mutating func replace(_ list: [Entry]) throws {
        let remaining = Set(list.map(\.id))
        let clean = list.map { point in
            var point = point
            if let id = point.related, !remaining.contains(id) { point.related = nil }
            return point
        }
        try archive?.write(clean)
        entries = clean
    }

    // The account scope never goes to disk. A fresh authenticated session can
    // unlock this device's file. Exclude it from backup and protect it at rest.
    private struct Archive {
        let file: URL
        let key: SymmetricKey

        init(directory: URL, scope: Data) throws {
            guard scope.count == 32 else { throw Failure.invalid }
            var directory = directory.appendingPathComponent("PrivateHistory", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            let name = SHA256.hash(data: scope).map { String(format: "%02x", $0) }.joined()
            file = directory.appendingPathComponent(name)
            key = SymmetricKey(data: scope)
        }

        func read() throws -> [Entry] {
            guard FileManager.default.fileExists(atPath: file.path) else { return [] }
            let box = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
            return try JSONDecoder().decode([Entry].self, from: AES.GCM.open(box, using: key))
        }

        func write(_ entries: [Entry]) throws {
            if entries.isEmpty {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
                return
            }
            let box = try AES.GCM.seal(JSONEncoder().encode(entries), using: key)
            guard let data = box.combined else { throw Failure.invalid }
            try data.write(to: file, options: [.atomic, .completeFileProtection])
        }
    }
}
