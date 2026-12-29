import Foundation

/// A rule chosen by the person who edits the shortcut. Anyone can run a
/// shortcut by hand. Its label can suggest a draft, never establish an event.
enum ShortcutRule: String, CaseIterable, Sendable {
    case chatGPT, gemini, claude, chatGPTStep, geminiStep, claudeStep
    case bookingEmail, receiptEmail, message, wallet, shoppingApp
    case chatGPTAlert, geminiAlert, claudeAlert
    case hotelAlert, rideAlert, flightAlert, renewalAlert, orderAlert, otherAlert, screenshot

    var preset: String? {
        switch self {
        case .chatGPT: return "ChatGPT Check-In"
        case .gemini: return "Gemini Check-In"
        case .claude: return "Claude Check-In"
        case .receiptEmail: return "Receipt Email"
        case .bookingEmail: return "Hotel Email"
        case .wallet: return "Wallet Tap"
        case .message: return "Order Text"
        default: return nil
        }
    }

    var draft: DecisionDraft {
        switch self {
        case .chatGPT, .chatGPTStep, .chatGPTAlert: return .init(source: .chatGPT, step: .research)
        case .gemini, .geminiStep, .geminiAlert: return .init(source: .gemini, step: .research)
        case .claude, .claudeStep, .claudeAlert: return .init(source: .claude, step: .research)
        case .hotelAlert: return .init(topic: .hotels, source: .notification, step: .purchase)
        case .rideAlert: return .init(topic: .rides, source: .notification, step: .purchase)
        case .flightAlert: return .init(topic: .travel, source: .notification, step: .purchase)
        case .renewalAlert: return .init(topic: .subscriptions, source: .notification, step: .purchase)
        case .orderAlert: return .init(topic: .shopping, source: .notification, step: .purchase)
        case .otherAlert: return .init(source: .notification, step: .purchase)
        case .screenshot: return .init()
        case .bookingEmail: return .init(topic: .hotels, source: .email, step: .purchase)
        case .receiptEmail: return .init(source: .email, step: .purchase)
        case .message: return .init(source: .message, step: .purchase)
        case .wallet: return .init(source: .wallet, step: .purchase)
        case .shoppingApp: return .init(source: .shoppingApp, step: .purchase)
        }
    }

    var purchase: Bool { self == .screenshot || draft.step == .purchase }

    var needsNewTrigger: Bool {
        switch self {
        case .chatGPTAlert, .geminiAlert, .claudeAlert, .hotelAlert, .rideAlert, .flightAlert,
             .renewalAlert, .orderAlert, .otherAlert, .screenshot: return true
        default: return false
        }
    }

    var explanation: String {
        switch self {
        case .chatGPT, .gemini, .claude:
            return "Did you get an answer from \(draft.source.rawValue)? Leaving an app can trigger this reminder even if you didn’t ask."
        case .chatGPTStep, .geminiStep, .claudeStep:
            return "Your shortcut names \(draft.source.rawValue). Only you can confirm whether it answered."
        case .chatGPTAlert, .geminiAlert, .claudeAlert:
            return "Did \(draft.source.rawValue) answer a question? A notification can be about something else."
        case .hotelAlert, .rideAlert, .flightAlert, .renewalAlert, .orderAlert, .otherAlert:
            return "Your shortcut suggests a purchase. Check the details before you continue."
        case .screenshot:
            return "Choose a screenshot to review. Nothing was imported automatically."
        case .bookingEmail, .receiptEmail, .message:
            return "Your rule can also match a cancellation. Continue only if you made a purchase."
        case .wallet:
            return "A tap can fail. Continue only if the payment went through."
        case .shoppingApp:
            return "Browsing can trigger this reminder. Continue only if you made a purchase."
        }
    }

    /// Only local alerts contain a fixed rule label. A stale or mismatched
    /// label falls back to an unfilled review, even on a cold launch.
    static func resolve(_ label: String?, purchase: Bool, delivered: Date, now: Date) -> Self? {
        guard let label, let rule = Self(rawValue: label), rule.purchase == purchase,
              (0..<86_400).contains(now.timeIntervalSince(delivered)) else { return nil }
        return rule
    }
}
