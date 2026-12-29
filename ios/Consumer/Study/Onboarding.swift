import Foundation

/// In-memory setup. Only the explicit AccountSetup projection can be saved.
struct Onboarding: Equatable {
    enum Step: CaseIterable {
        case start, email, code, name, birth, home, picture, choices, review
    }

    enum Method: String, CaseIterable {
        case apple = "Apple", google = "Google", email = "Email"
    }

    enum SignIn: Equatable {
        case apple
        case google
        case email(String)
        case returning
    }

    enum Permission: String {
        case notAsked = "Not asked", allowed = "Allowed", denied = "Not allowed", skipped = "Skipped"
    }

    enum Assistant: String, CaseIterable {
        case siri = "Siri", chatGPT = "ChatGPT", claude = "Claude", gemini = "Gemini", muse = "Muse", other = "Other"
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
            case .merchants: return "In-store shopping"
            }
        }

        var prompt: String {
            switch self {
            case .purchases: return "See what you order most often, from groceries to a new pair of shoes."
            case .rides: return "Bring your rides and flights together without sharing routes, fares or addresses."
            case .assistants: return "If AI helped you shop, share the purchase category for $0.25 in simulated credit."
            case .places: return "Tell us what you pick up at your favorite spots without sharing your location."
            case .bills: return "Add the bills you pay each month, from streaming plans to phone service."
            case .merchants: return "Pair a participating store or add a receipt from your last shopping trip."
            }
        }

        var shortTitle: String {
            switch self {
            case .purchases: return "Online orders"
            case .rides: return "Rides & travel"
            case .assistants: return "AI assistants"
            case .places: return "Local spots"
            case .bills: return "Subscriptions & bills"
            case .merchants: return "In-store shopping"
            }
        }
    }

    struct Share: Equatable {
        let addedAt: Date
    }

    enum Section: String, CaseIterable {
        case account = "Account", you = "About you", permissions = "Permissions"
        case sharing = "What you share", choices = "Privacy choices"
    }

    struct Line: Equatable {
        let section: Section, title: String, value: String
    }

    enum BirthAnswer: Equatable {
        case invalid, underAge, adult
    }

    static let demoCode = "246810"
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

    private(set) var method: Method?
    private(set) var signIn: SignIn?
    private(set) var name: String?
    private(set) var birth: DateComponents?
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

    /// Apple and Google need no email address or emailed code.
    var steps: [Step] {
        Step.allCases.filter { ($0 != .email && $0 != .code) || method == .email }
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

    /// Choosing a method replaces an earlier one. Email is not signed in until an address is given.
    mutating func choose(_ method: Method) {
        self.method = method
        switch method {
        case .apple: signIn = .apple
        case .google: signIn = .google
        case .email: if case .email = signIn {} else { signIn = nil }
        }
    }

    /// A whole date in one box, such as 4/23/1990, split into two-digit month and day and a four-digit year.
    static func birthParts(in text: String) -> (month: String, day: String, year: String)? {
        let pieces = text.split { !($0.isASCII && $0.isNumber) }.map(String.init)
        guard pieces.count == 3, (1...2).contains(pieces[0].count), (1...2).contains(pieces[1].count),
              pieces[2].count == 4 else { return nil }
        func padded(_ piece: String) -> String { piece.count == 1 ? "0" + piece : piece }
        return (padded(pieces[0]), padded(pieces[1]), pieces[2])
    }

    mutating func signIn(email: String) -> Bool {
        guard let email = Self.validEmail(email) else { return false }
        method = .email
        signIn = .email(email)
        return true
    }

    mutating func markReturning() { signIn = .returning }

    func accepts(code: String) -> Bool {
        code.trimmingCharacters(in: .whitespacesAndNewlines) == Self.demoCode
    }

    mutating func setName(first: String, last: String) -> Bool {
        let parts = [first, last].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.allSatisfy({ part in
            part.unicodeScalars.count <= 60 && part.rangeOfCharacter(from: .letters) != nil &&
                part.range(of: #"^[\p{L}\p{M}\p{Pd} .·’'ʻʼ]+$"#, options: .regularExpression) != nil
        }) else { return false }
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
        birth = parts
        return .adult
    }

    mutating func setHome(state: String, zip: String) -> Bool {
        guard let match = Self.state(matching: state), let zip = Self.validZIP(zip) else { return false }
        self.state = match.name
        self.zip = zip
        return true
    }

    mutating func turnOn(_ area: LifeArea, at now: Date) {
        if areas[area] == nil { areas[area] = Share(addedAt: now) }
    }

    mutating func turnOff(_ area: LifeArea) {
        areas[area] = nil
        if area == .assistants { assistants = [] }
    }

    mutating func setAllSources(_ enabled: Bool, at now: Date) {
        for area in LifeArea.allCases {
            if enabled { turnOn(area, at: now) } else { turnOff(area) }
        }
    }

    mutating func toggle(_ assistant: Assistant) {
        guard areas[.assistants] != nil else { return }
        if assistants.remove(assistant) == nil { assistants.insert(assistant) }
    }

    var picture: String {
        switch areas.count {
        case 0: return "No shortcuts added"
        case 1: return "1 shortcut added"
        default: return "\(areas.count) shortcuts added"
        }
    }

    func status(of area: LifeArea) -> String {
        areas[area] == nil ? "Not added" : "Shortcut added"
    }

    mutating func finish(at now: Date) {
        finishedAt = now
    }

    /// Every answer and choice, in the order it was asked.
    func receipt(demo: Bool = true) -> [Line] {
        var lines: [Line] = []
        func add(_ section: Section, _ title: String, _ value: String) {
            lines.append(Line(section: section, title: title, value: value))
        }
        let label = demo ? " (demo)" : ""
        switch signIn {
        case .apple: add(.account, "Sign-in", "Apple\(label)")
        case .google: add(.account, "Sign-in", "Google\(label)")
        case .email(let email): add(.account, "Sign-in", "Email\(label) · \(email)")
        case .returning: add(.account, "Sign-in", "Saved session on this iPhone")
        case nil: add(.account, "Sign-in", "None")
        }
        add(.account, "Terms and Privacy Policy", signIn == nil ? "Not shown" : "Shown at sign-up")
        add(.you, "Legal name", name ?? "Not given")
        if let parts = birth {
            add(.you, "Date of birth",
                String(format: "%02d/%02d/%04d · 18 or over", parts.month ?? 0, parts.day ?? 0, parts.year ?? 0))
        } else {
            add(.you, "Date of birth", "Not given")
        }
        add(.you, "Home", [state, zip].compactMap { $0 }.joined(separator: " ").nonEmpty ?? "Not given")
        add(.permissions, "Location services",
            location == .notAsked ? "Optional · Set up in Nearby shops" : location == .allowed ? "Allowed while using the app" : "\(location.rawValue) · Typed ZIP used")
        add(.permissions, "Notifications",
            notifications == .notAsked ? "Optional · Offers wait in the inbox" : notifications == .allowed ? "Allowed" : "\(notifications.rawValue) · Offers wait in the inbox")
        for area in LifeArea.allCases {
            add(.sharing, area.title, status(of: area))
        }
        if areas[.assistants] != nil {
            let used = Assistant.allCases.filter(assistants.contains).map(\.rawValue).joined(separator: ", ")
            add(.sharing, "Assistants you use", used.nonEmpty ?? "None chosen")
        }
        add(.choices, "Reward program", rewardProgram ? "Joined · \(Self.reward)" : "Not joined")
        add(.choices, "Precise location", preciseLocation ? "Agreed" : "Not agreed")
        add(.choices, "App analytics", analytics ? "Agreed" : "Not agreed")
        return lines
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
