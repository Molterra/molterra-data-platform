import Foundation

/// Session-only. A signal from a shortcut isn't evidence of an AI conversation.
/// Only the person using the app can confirm a question.
struct AssistantCheckIns: Equatable {
    private(set) var questions = 0

    mutating func confirm() { questions += 1 }

    var summary: String {
        questions == 1 ? "1 question confirmed" : "\(questions) questions confirmed"
    }
}

enum ReminderPolicy {
    static let identifier = "consumer.checkin"
    static let preference = "checkInRemindersOnThisPhone"
    static let title = "Purchase study"
    static let body = "Bought something? Review a category for a possible $0.25 simulated credit."

    enum Result: Equatable {
        case off, blocked, recent, ready, failed
    }

    static func evaluate(enabled: Bool, authorized: Bool, lastAlert: Date?, now: Date) -> Result {
        guard enabled else { return .off }
        guard authorized else { return .blocked }
        if let lastAlert, now.timeIntervalSince(lastAlert) < 30 * 60 { return .recent }
        return .ready
    }
}
