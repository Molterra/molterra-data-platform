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

struct ConsumerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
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
    static let shared = AssistantReminders()
    private let center = UNUserNotificationCenter.current()
    private var generation = UUID()
    private var sending = false
    private var lastSubmission: Date?
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: ReminderPolicy.preference)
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
                UserDefaults.standard.set(true, forKey: ReminderPolicy.preference)
            }
        } catch {
            if request == generation { blocked = true }
        }
    }

    func disable() {
        generation = UUID()
        enabled = false
        openReview = false
        UserDefaults.standard.removeObject(forKey: ReminderPolicy.preference)
        cancelAlert()
    }

    func cancelAlert() {
        let ids = [ReminderPolicy.identifier]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func reset() {
        disable()
        session = AssistantCheckIns()
        lastSubmission = nil
    }

    func send(test: Bool = false) async -> ReminderPolicy.Result {
        guard enabled else { return .off }
        guard !sending else { return .recent }
        sending = true
        defer { sending = false }
        let request = generation
        let settings = await center.notificationSettings()
        let active = await center.deliveredNotifications()
        let latest = active.filter { $0.request.identifier == ReminderPolicy.identifier }.map(\.date).max()
        let now = Date()
        let result = ReminderPolicy.evaluate(enabled: enabled && generation == request,
            authorized: [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus),
            lastAlert: test ? nil : [latest, lastSubmission].compactMap { $0 }.max(), now: now)
        guard result == .ready else { return result }
        let content = UNMutableNotificationContent()
        content.title = ReminderPolicy.title
        content.body = ReminderPolicy.body
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: ReminderPolicy.identifier, content: content, trigger: nil))
            guard generation == request else { cancelAlert(); return .off }
            lastSubmission = now
            return .ready
        } catch { return .failed }
    }
}

final class ConsumerAlerts: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard notification.request.identifier == ReminderPolicy.identifier,
              await AssistantReminders.shared.enabled else { return [] }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              response.notification.request.identifier == ReminderPolicy.identifier else { return }
        await MainActor.run {
            let reminders = AssistantReminders.shared
            if reminders.enabled { reminders.openReview = true }
        }
    }
}
