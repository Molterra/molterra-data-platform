import Foundation

enum ReminderTemplate {
    // A release build may opt in to one team-reviewed iCloud shortcut.
    static func url(from setting: String?) -> URL? {
        let prefix = "https://www.icloud.com/shortcuts/"
        guard let setting, setting.hasPrefix(prefix) else { return nil }
        let id = setting.dropFirst(prefix.count)
        guard id.count == 32, id.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return URL(string: setting)
    }
}
