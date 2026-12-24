import Foundation

/// Sign-up answers and consent choices for the demo. Held in memory only: nothing is
/// sent anywhere, and a life-area choice records the decision without collecting content.
struct Onboarding: Equatable {
    enum Step: CaseIterable {
        case welcome, account, code, name, birth, home, location, notifications, picture, choices, review
    }

    enum SignIn: Equatable {
        case apple
        case email(String)
    }

    enum Permission: String {
        case notAsked = "Not asked", allowed = "Allowed", denied = "Not allowed", skipped = "Skipped"
    }

    enum Assistant: String, CaseIterable {
        case chatGPT = "ChatGPT", claude = "Claude", gemini = "Gemini", muse = "Muse", other = "Other"
    }

    enum LifeArea: String, CaseIterable, Identifiable {
        case purchases, rides, assistants, places, bills, merchants
        var id: String { rawValue }

        var title: String {
            switch self {
            case .purchases: return "Purchases and receipts"
            case .rides: return "Rides and travel"
            case .assistants: return "AI assistants"
            case .places: return "Location and places"
            case .bills: return "Subscriptions and bills"
            case .merchants: return "Partner merchants"
            }
        }

        var icon: String {
            switch self {
            case .purchases: return "envelope"
            case .rides: return "car"
            case .assistants: return "bubble.left.and.bubble.right"
            case .places: return "mappin.and.ellipse"
            case .bills: return "creditcard"
            case .merchants: return "bag"
            }
        }

        var collected: String {
            switch self {
            case .purchases: return "The category of a purchase, such as Groceries. Not the receipt, amount or merchant name."
            case .rides: return "The category of a trip, such as Ride or Flight. Not routes, addresses or fares."
            case .assistants: return "The topic category of a chat you choose to share. Not the conversation text."
            case .places: return "The category of a place you visit, such as Grocery store. Not a location trail."
            case .bills: return "The category of a subscription or bill, such as Streaming. Not account numbers, balances or amounts."
            case .merchants: return "The category of a purchase at a partner merchant. Not the receipt, amount or merchant name."
            }
        }

        var how: String {
            switch self {
            case .purchases: return "You forward receipts to a private Molterra address."
            case .rides: return "You forward emailed receipts from Uber and similar services."
            case .assistants: return "A Safari extension on AI sites, or Molterra’s own AI chat."
            case .places: return "Your phone’s location while the app is open, if you allow it."
            case .bills: return "A card or bank link that you set up."
            case .merchants: return "A partner’s checkout tells Molterra an eligible purchase happened."
            }
        }

        var purpose: String { "First-party research on \(title.lowercased())" }

        var routes: [String] {
            switch self {
            case .purchases: return ["Create a receipt forwarding address"]
            case .rides: return ["Forward ride and travel receipts"]
            case .assistants: return ["Add the Safari extension", "Use Molterra AI chat"]
            case .places: return ["Use location while the app is open"]
            case .bills: return ["Link a card", "Link a bank account"]
            case .merchants: return ["Connect the sample merchant"]
            }
        }
    }

    struct Share: Equatable {
        let consentedAt: Date
        var route: String?
    }

    struct Line: Equatable {
        let title: String, value: String
    }

    enum BirthAnswer: Equatable {
        case invalid, underAge, adult
    }

    static let demoCode = "246810"
    static let recipient = "Molterra"
    static let retention = "Up to 30 days from each approval"
    static let reward = "\(SampleStudy.amount(SampleStudy.rewardCents)) simulated USD per accepted offer"

    static let states: [(code: String, name: String)] = [
        ("AL", "Alabama"), ("AK", "Alaska"), ("AZ", "Arizona"), ("AR", "Arkansas"), ("CA", "California"),
        ("CO", "Colorado"), ("CT", "Connecticut"), ("DE", "Delaware"), ("DC", "District of Columbia"),
        ("FL", "Florida"), ("GA", "Georgia"), ("HI", "Hawaii"), ("ID", "Idaho"), ("IL", "Illinois"),
        ("IN", "Indiana"), ("IA", "Iowa"), ("KS", "Kansas"), ("KY", "Kentucky"), ("LA", "Louisiana"),
        ("ME", "Maine"), ("MD", "Maryland"), ("MA", "Massachusetts"), ("MI", "Michigan"), ("MN", "Minnesota"),
        ("MS", "Mississippi"), ("MO", "Missouri"), ("MT", "Montana"), ("NE", "Nebraska"), ("NV", "Nevada"),
        ("NH", "New Hampshire"), ("NJ", "New Jersey"), ("NM", "New Mexico"), ("NY", "New York"),
        ("NC", "North Carolina"), ("ND", "North Dakota"), ("OH", "Ohio"), ("OK", "Oklahoma"), ("OR", "Oregon"),
        ("PA", "Pennsylvania"), ("RI", "Rhode Island"), ("SC", "South Carolina"), ("SD", "South Dakota"),
        ("TN", "Tennessee"), ("TX", "Texas"), ("UT", "Utah"), ("VT", "Vermont"), ("VA", "Virginia"),
        ("WA", "Washington"), ("WV", "West Virginia"), ("WI", "Wisconsin"), ("WY", "Wyoming")
    ]

    private(set) var signIn: SignIn?
    private(set) var name: String?
    private(set) var birth: Date?
    private(set) var ineligible = false
    private(set) var state: String?
    private(set) var zip: String?
    var location = Permission.notAsked
    var notifications = Permission.notAsked
    private(set) var areas: [LifeArea: Share] = [:]
    private(set) var assistants: Set<Assistant> = []
    var rewardProgram = false
    var preciseLocation = false
    var analytics = false
    private(set) var finishedAt: Date?

    /// Sign in with Apple needs no emailed code.
    var steps: [Step] {
        Step.allCases.filter { $0 != .code || signIn != .apple }
    }

    func step(after step: Step) -> Step? {
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else { return nil }
        return steps[index + 1]
    }

    func step(before step: Step) -> Step? {
        guard let index = steps.firstIndex(of: step), index > 0 else { return nil }
        return steps[index - 1]
    }

    static func validEmail(_ text: String) -> String? {
        let email = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, email.count <= 254,
              !email.contains(where: { $0.isWhitespace }) else { return nil }
        let labels = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return nil }
        return email
    }

    static func state(matching text: String) -> (code: String, name: String)? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return states.first { $0.code.lowercased() == query || $0.name.lowercased() == query }
    }

    static func validZIP(_ text: String) -> String? {
        let zip = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return zip.count == 5 && zip.allSatisfy { $0.isASCII && $0.isNumber } ? zip : nil
    }

    mutating func signInWithApple() {
        signIn = .apple
    }

    mutating func signIn(email: String) -> Bool {
        guard let email = Self.validEmail(email) else { return false }
        signIn = .email(email)
        return true
    }

    func accepts(code: String) -> Bool {
        code.trimmingCharacters(in: .whitespacesAndNewlines) == Self.demoCode
    }

    mutating func setName(first: String, last: String) -> Bool {
        let parts = [first, last].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.allSatisfy({ !$0.isEmpty && $0.count <= 60 }) else { return false }
        name = parts.joined(separator: " ")
        return true
    }

    /// An under-18 answer clears every answer so far and keeps no birth date.
    mutating func setBirth(month: String, day: String, year: String, now: Date,
                           calendar: Calendar = Calendar(identifier: .gregorian)) -> BirthAnswer {
        guard let month = Int(month), let day = Int(day), let year = Int(year), year >= 1000 else { return .invalid }
        let parts = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: parts),
              calendar.component(.month, from: date) == month, calendar.component(.day, from: date) == day,
              date <= now,
              let age = calendar.dateComponents([.year], from: date, to: now).year, age <= 120 else { return .invalid }
        guard age >= 18 else {
            self = Onboarding()
            ineligible = true
            return .underAge
        }
        birth = date
        return .adult
    }

    mutating func setHome(state: String, zip: String) -> Bool {
        guard let match = Self.state(matching: state), let zip = Self.validZIP(zip) else { return false }
        self.state = match.name
        self.zip = zip
        return true
    }

    mutating func turnOn(_ area: LifeArea, at now: Date) {
        if areas[area] == nil { areas[area] = Share(consentedAt: now, route: nil) }
    }

    mutating func turnOff(_ area: LifeArea) {
        areas[area] = nil
        if area == .assistants { assistants = [] }
    }

    mutating func connect(_ area: LifeArea, route: String) {
        guard areas[area] != nil, area.routes.contains(route) else { return }
        areas[area]?.route = route
    }

    mutating func toggle(_ assistant: Assistant) {
        guard areas[.assistants] != nil else { return }
        if assistants.remove(assistant) == nil { assistants.insert(assistant) }
    }

    var picture: String { "\(areas.count) of \(LifeArea.allCases.count) areas on" }

    func status(of area: LifeArea) -> String {
        guard let share = areas[area] else { return "Off" }
        return share.route.map { "On · \($0)" } ?? "On · Not connected yet"
    }

    mutating func finish(at now: Date) {
        finishedAt = now
    }

    /// Every answer and choice, in the order it was asked.
    func receipt(calendar: Calendar = Calendar(identifier: .gregorian)) -> [Line] {
        var lines: [Line] = []
        switch signIn {
        case .apple: lines.append(Line(title: "Sign-in", value: "Apple (demo)"))
        case .email(let email): lines.append(Line(title: "Sign-in", value: "Email (demo) · \(email)"))
        case nil: lines.append(Line(title: "Sign-in", value: "None"))
        }
        lines.append(Line(title: "Terms and Privacy Policy", value: signIn == nil ? "Not shown" : "Shown at sign-up"))
        lines.append(Line(title: "Legal name", value: name ?? "Not given"))
        if let birth {
            let parts = calendar.dateComponents([.year, .month, .day], from: birth)
            lines.append(Line(title: "Date of birth",
                              value: String(format: "%02d/%02d/%04d · 18 or over", parts.month ?? 0, parts.day ?? 0, parts.year ?? 0)))
        } else {
            lines.append(Line(title: "Date of birth", value: "Not given"))
        }
        lines.append(Line(title: "Home", value: [state, zip].compactMap { $0 }.joined(separator: " ").nonEmpty ?? "Not given"))
        lines.append(Line(title: "Location services",
                          value: location == .allowed ? "Allowed while using the app" : "\(location.rawValue) · Typed ZIP used"))
        lines.append(Line(title: "Notifications",
                          value: notifications == .allowed ? "Allowed" : "\(notifications.rawValue) · Offers wait in the inbox"))
        lines.append(Line(title: "Data picture", value: picture))
        for area in LifeArea.allCases {
            lines.append(Line(title: area.title, value: status(of: area)))
        }
        if areas[.assistants] != nil {
            let used = Assistant.allCases.filter(assistants.contains).map(\.rawValue).joined(separator: ", ")
            lines.append(Line(title: "Assistants you use", value: used.nonEmpty ?? "None chosen"))
        }
        lines.append(Line(title: "Reward program", value: rewardProgram ? "Joined · \(Self.reward)" : "Not joined"))
        lines.append(Line(title: "Precise location", value: preciseLocation ? "Agreed" : "Not agreed"))
        lines.append(Line(title: "App analytics", value: analytics ? "Agreed" : "Not agreed"))
        return lines
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
