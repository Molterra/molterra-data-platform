import AppIntents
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

struct ConsumerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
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
    private(set) var checkoutID: UUID?
    @Published var remoteOffer: UUID?

    func cancelAlert() {
        receiptID = nil
        checkoutID = nil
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

    func send(test: Bool = false, file: LocalReceipt? = nil, offer: ShoppingOffer? = nil) async -> ReminderPolicy.Result {
        guard enabled else { return .off }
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
        if purchase {
            content.title = offer != nil ? "New checkout offer" : file != nil ? "New receipt to review" : "Did you make a purchase?"
            let amount = SampleStudy.amount(offer?.rewardCents ?? SampleStudy.rewardCents)
            content.body = offer != nil
                ? "Share one purchase category for \(amount) in simulated credit."
                : "Review a purchase for a possible \(amount) in simulated credit."
        }
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            guard generation == request else { cancelAlert(); return .off }
            receiptID = file?.id
            checkoutID = offer?.id
            lastSubmission = now
            return .ready
        } catch { return .failed }
    }
}

final class ConsumerAlerts: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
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
           notification.request.content.userInfo["checkoutOffer"] as? String != nil { return [.banner, .list, .sound] }
        guard await AssistantReminders.target(for: notification.request.identifier)?.enabled == true else { return [] }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let id = response.notification.request.identifier
        if response.notification.request.trigger is UNPushNotificationTrigger,
           let value = response.notification.request.content.userInfo["checkoutOffer"] as? String,
           let key = UUID(uuidString: value) {
            await MainActor.run { AssistantReminders.purchases.remoteOffer = key }
            return
        }
        await MainActor.run {
            if let target = AssistantReminders.target(for: id), target.enabled { target.openReview = true }
        }
    }
}
