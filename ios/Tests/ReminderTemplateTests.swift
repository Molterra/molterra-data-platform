import XCTest
@testable import MolterraMobileCore

final class ReminderTemplateTests: XCTestCase {
    func testOnlyTheCanonicalSharedShortcutCanAppearInAccount() {
        let id = String(repeating: "aB01", count: 8)
        let link = "https://www.icloud.com/shortcuts/" + id
        XCTAssertEqual(ReminderTemplate.url(from: link)?.absoluteString, link)
        let unsupported: [String?] = [
            nil, "", "$(MOLTERRA_REMINDER_TEMPLATE_URL)", "shortcuts://create-shortcut",
            "https://example.org/shortcuts/" + id, "https://www.icloud.com@example.org/shortcuts/" + id,
            "https://www.icloud.com/shortcuts/" + id.dropLast(), link + "/", link + "?input=clipboard",
            link + "#preview", "https://www.icloud.com/shortcuts/" + String(repeating: "é", count: 16),
        ]
        for value in unsupported {
            XCTAssertNil(ReminderTemplate.url(from: value), value ?? "missing setting")
        }
    }
}
