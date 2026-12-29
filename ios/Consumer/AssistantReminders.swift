import AppIntents
import CryptoKit
import SwiftUI
import UserNotifications

/// Place after an assistant action or in a personal automation. No prompt,
/// response, provider or participant identifier is passed to this action.
struct RemindAfterAI: AppIntent {
    static var title: LocalizedStringResource = "AI Check-In"
    static var description = IntentDescription("Request a local study reminder. No question or answer is read.")
    static var isDiscoverable: Bool = true

    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.shared.send()
        return .result()
    }
}

/// A personal Mail, Messages or Wallet rule can run this in the background.
/// Trigger details stay in Shortcuts. The rule alone earns no credit.
struct ReviewPurchase: AppIntent {
    static var title: LocalizedStringResource = "Purchase Check-In"
    static var description = IntentDescription("Ask about a possible purchase without passing in a message or payment.")
    static var isDiscoverable: Bool = true

    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.purchases.send()
        return .result()
    }
}

extension ShortcutRule: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Reminder rule"
    static var caseDisplayRepresentations: [ShortcutRule: DisplayRepresentation] = [
        .chatGPT: "Leaving ChatGPT", .gemini: "Leaving Gemini", .claude: "Leaving Claude",
        .chatGPTStep: "ChatGPT step", .geminiStep: "Gemini step", .claudeStep: "Claude step",
        .chatGPTAlert: "ChatGPT notification", .geminiAlert: "Gemini notification", .claudeAlert: "Claude notification",
        .hotelAlert: "Hotel notification", .orderAlert: "Order notification", .rideAlert: "Ride notification",
        .flightAlert: "Flight notification", .renewalAlert: "Renewal notification", .otherAlert: "Other purchase notification",
        .screenshot: "Screenshot saved",
        .bookingEmail: "Hotel email", .receiptEmail: "Receipt email", .message: "Confirmation text",
        .wallet: "Wallet tap", .shoppingApp: "Leaving a shopping app"
    ]
}

struct RemindFromRule: AppIntent {
    static var title: LocalizedStringResource = "Remind Me After"
    static var description = IntentDescription("Pick a rule in Shortcuts. Molterra receives only that label and asks you to review it.")
    @Parameter(title: "Rule") var rule: ShortcutRule

    static var parameterSummary: some ParameterSummary {
        Summary("Remind me after \(\.$rule)")
    }

    func perform() async throws -> some IntentResult {
        let reminders = await (rule.purchase ? AssistantReminders.purchases : AssistantReminders.shared)
        _ = await reminders.send(rule: rule)
        return .result()
    }
}

// One published, parameter-free action per common trigger. These actions
// can run without passing the automation input to Molterra.
struct ChatGPTReminder: AppIntent {
    static var title: LocalizedStringResource = "ChatGPT Check-In"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.shared.send(rule: .chatGPT)
        return .result()
    }
}

struct GeminiReminder: AppIntent {
    static var title: LocalizedStringResource = "Gemini Check-In"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.shared.send(rule: .gemini)
        return .result()
    }
}

struct ClaudeReminder: AppIntent {
    static var title: LocalizedStringResource = "Claude Check-In"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.shared.send(rule: .claude)
        return .result()
    }
}

struct MailReceiptReminder: AppIntent {
    static var title: LocalizedStringResource = "Receipt Email"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.purchases.send(rule: .receiptEmail)
        return .result()
    }
}

struct ReservationReminder: AppIntent {
    static var title: LocalizedStringResource = "Hotel Email"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.purchases.send(rule: .bookingEmail)
        return .result()
    }
}

struct CardTapReminder: AppIntent {
    static var title: LocalizedStringResource = "Wallet Tap"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.purchases.send(rule: .wallet)
        return .result()
    }
}

struct OrderTextReminder: AppIntent {
    static var title: LocalizedStringResource = "Order Text"
    static var description = IntentDescription("Request a private reminder without sending any content.")
    func perform() async throws -> some IntentResult {
        _ = await AssistantReminders.purchases.send(rule: .message)
        return .result()
    }
}

struct ConsumerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ChatGPTReminder(), phrases: ["Check my AI search with \(.applicationName)"],
                    shortTitle: "ChatGPT Check-In", systemImageName: "bubble.left")
        AppShortcut(intent: GeminiReminder(), phrases: ["Check my Gemini search with \(.applicationName)"],
                    shortTitle: "Gemini Check-In", systemImageName: "sparkles")
        AppShortcut(intent: ClaudeReminder(), phrases: ["Check my Claude search with \(.applicationName)"],
                    shortTitle: "Claude Check-In", systemImageName: "text.bubble")
        AppShortcut(intent: MailReceiptReminder(), phrases: ["Check a receipt with \(.applicationName)"],
                    shortTitle: "Receipt Email", systemImageName: "envelope")
        AppShortcut(intent: ReservationReminder(), phrases: ["Review a hotel email with \(.applicationName)"],
                    shortTitle: "Hotel Email", systemImageName: "bed.double")
        AppShortcut(intent: CardTapReminder(), phrases: ["Check a card tap with \(.applicationName)"],
                    shortTitle: "Wallet Tap", systemImageName: "creditcard")
        AppShortcut(intent: OrderTextReminder(), phrases: ["Check an order text with \(.applicationName)"],
                    shortTitle: "Order Text", systemImageName: "message")
        AppShortcut(
            intent: RemindFromRule(),
            phrases: ["Review a reminder with \(.applicationName)"],
            shortTitle: "Remind Me After",
            systemImageName: "bell"
        )
        AppShortcut(
            intent: ReviewPurchase(),
            phrases: ["Review a purchase with \(.applicationName)"],
            shortTitle: "Purchase Check-In",
            systemImageName: "bag"
        )
        AppShortcut(
            intent: RemindAfterAI(),
            phrases: ["Check in with \(.applicationName)", "Remind me using \(.applicationName)"],
            shortTitle: "AI Check-In",
            systemImageName: "bubble.left.and.text.bubble.right"
        )
    }
}

@MainActor
final class AssistantReminders: ObservableObject {
    static let shared = AssistantReminders(purchase: false)
    static let purchases = AssistantReminders(purchase: true)
    private let identifier: String
    private let preference: String
    private let purchase: Bool

    private init(purchase: Bool) {
        self.purchase = purchase
        identifier = purchase ? "consumer.purchase" : ReminderPolicy.identifier
        preference = purchase ? "purchaseAlertsOnThisPhone" : ReminderPolicy.preference
        enabled = UserDefaults.standard.bool(forKey: preference)
    }

    static func target(for id: String) -> AssistantReminders? {
        [shared, purchases].first { $0.identifier == id }
    }

    private let center = UNUserNotificationCenter.current()
    private var generation = UUID()
    private var sending = false
    private var lastSubmission: Date?
    @Published private(set) var enabled: Bool
    @Published private(set) var blocked = false
    @Published var openReview = false
    @Published var session = AssistantCheckIns()

    func refresh() async {
        let settings = await center.notificationSettings()
        blocked = settings.authorizationStatus == .denied
    }

    func enable() async {
        let request = generation
        do {
            let allowed = try await center.requestAuthorization(options: [.alert, .sound])
            guard request == generation else { return }
            blocked = !allowed
            if allowed {
                enabled = true
                UserDefaults.standard.set(true, forKey: preference)
            }
        } catch {
            if request == generation { blocked = true }
        }
    }

    func disable() {
        generation = UUID()
        lastSubmission = nil
        enabled = false
        openReview = false
        UserDefaults.standard.removeObject(forKey: preference)
        cancelAlert()
    }

    private(set) var receiptID: Data?
    private var fileAlert: String?
    private(set) var needsInbox = false
    private(set) var openedRule: ShortcutRule?

    func openedLocal(file: String?, checkout: UUID?, label: String?, delivered: Date) {
        guard enabled else { return }
        if let checkout {
            remoteOffer = checkout
            cancelAlert()
        } else {
            openedRule = file == nil ? ShortcutRule.resolve(label, purchase: purchase, delivered: delivered, now: Date()) : nil
            needsInbox = file != nil && (fileAlert != file || receiptID == nil)
            if file == nil { receiptID = nil }
            openReview = true
        }
    }
    @Published var remoteOffer: UUID?

    func cancelAlert() {
        openedRule = nil
        receiptID = nil
        fileAlert = nil
        needsInbox = false
        let ids = [identifier]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func reset() {
        disable()
        remoteOffer = nil
        session = AssistantCheckIns()
        lastSubmission = nil
    }

    func send(test: Bool = false, file: LocalReceipt? = nil, offer: ShoppingOffer? = nil,
              rule: ShortcutRule? = nil) async -> ReminderPolicy.Result {
        guard enabled else { return .off }
        if let rule, rule.purchase != purchase || file != nil || offer != nil { return .failed }
        guard !sending else { return .recent }
        sending = true
        defer { sending = false }
        let request = generation
        let settings = await center.notificationSettings()
        let active = await center.deliveredNotifications()
        let latest = active.filter { $0.request.identifier == identifier }.map(\.date).max()
        let now = Date()
        let result = ReminderPolicy.evaluate(enabled: enabled && generation == request,
            authorized: [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus),
            lastAlert: test ? nil : [latest, lastSubmission].compactMap { $0 }.max(), now: now)
        guard result == .ready else { return result }
        let content = UNMutableNotificationContent()
        content.title = ReminderPolicy.title
        content.body = ReminderPolicy.body
        if let rule {
            content.userInfo["rule"] = rule.rawValue
            content.title = "Your check-in"
            content.body = "Want to save a topic privately? You can link a purchase later."
        }
        if rule == .screenshot {
            content.body = "Choose an item to review privately when you’re ready."
        } else if purchase {
            content.title = offer != nil ? "New checkout offer" : file != nil ? "New receipt to review" : "Did you make a purchase?"
            let amount = SampleStudy.amount(offer?.rewardCents ?? SampleStudy.rewardCents)
            content.body = offer != nil
                ? "Share one purchase category for \(amount) in simulated credit."
                : "Review a purchase for a possible \(amount) in simulated credit."
        }
        let reference = file == nil ? nil : UUID().uuidString
        if let reference { content.userInfo["receipt"] = reference }
        if let offer { content.userInfo["checkoutOffer"] = offer.id.uuidString }
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            guard generation == request else { cancelAlert(); return .off }
            receiptID = file?.id
            fileAlert = reference
            lastSubmission = now
            return .ready
        } catch { return .failed }
    }
}

final class ConsumerAlerts: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private static let destinationKey = "storePushFingerprint"
    @MainActor static var fingerprint: String? { UserDefaults.standard.string(forKey: destinationKey) }

    @MainActor static func remember(_ device: Data) {
        let hex = device.map { String(format: "%02x", $0) }.joined()
        let hash = SHA256.hash(data: Data(hex.utf8)).map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hash, forKey: destinationKey)
    }

    @MainActor static func stopPush() async {
        UserDefaults.standard.removeObject(forKey: destinationKey)
        UIApplication.shared.unregisterForRemoteNotifications()
        let alerts = AssistantReminders.purchases
        alerts.remoteOffer = nil
        let center = UNUserNotificationCenter.current()
        let ids = await center.deliveredNotifications().filter {
            $0.request.content.userInfo["checkoutOffer"] != nil
        }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    @MainActor private static var waiting: CheckedContinuation<Data, Error>?
    @MainActor private static var registration: UUID?

    @MainActor static func register() async throws -> Data {
        guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]),
              waiting == nil else { throw AccountError.unavailable }
        let request = UUID()
        registration = request
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            UIApplication.shared.registerForRemoteNotifications()
            Task {
                try? await Task.sleep(for: .seconds(12))
                if registration == request { finish(nil) }
            }
        }
    }

    @MainActor private static func finish(_ device: Data?) {
        registration = nil
        if let device { waiting?.resume(returning: device) }
        else { waiting?.resume(throwing: AccountError.unavailable) }
        waiting = nil
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Self.finish(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Self.finish(nil)
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        if notification.request.trigger is UNPushNotificationTrigger,
           notification.request.content.userInfo["checkoutOffer"] as? String != nil {
            return await Self.fingerprint == nil ? [] : [.banner, .list, .sound]
        }
        if notification.request.trigger is UNLocationNotificationTrigger,
           await NearbyReminder.shared.matches(notification.request.identifier) { return [.banner, .list, .sound] }
        guard await AssistantReminders.target(for: notification.request.identifier)?.enabled == true else { return [] }
        return [.banner, .list, .sound]
    }

    // When a banner brings the app forward, UIKit updates the scene snapshot
    // synchronously from this completion. The async delegate bridge can call
    // it on a worker thread even after routing on MainActor.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let tapped = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let id = response.notification.request.identifier
        let fields = response.notification.request.content.userInfo
        let checkout = (fields["checkoutOffer"] as? String).flatMap(UUID.init(uuidString:))
        let file = fields["receipt"] as? String
        let label = fields["rule"] as? String
        let delivered = response.notification.date
        let location = response.notification.request.trigger is UNLocationNotificationTrigger
        let push = response.notification.request.trigger is UNPushNotificationTrigger
        Task { @MainActor in
            defer { completionHandler() }
            guard tapped else { return }
            if location {
                NearbyReminder.shared.tapped(id, at: delivered)
            } else if push {
                if Self.fingerprint != nil, let checkout { AssistantReminders.purchases.remoteOffer = checkout }
            } else {
                AssistantReminders.target(for: id)?.openedLocal(file: file, checkout: checkout, label: label, delivered: delivered)
            }
        }
    }
}
