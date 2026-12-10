import AppIntents

struct ShowMolterraReminder: AppIntent {
    static var title: LocalizedStringResource = "Show Molterra Reminder"
    static var description = IntentDescription("Shows a short reminder on this iPhone.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "Check in with Molterra when you have a moment.")
    }
}

struct MolterraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowMolterraReminder(),
            phrases: ["Show my \(.applicationName) reminder"],
            shortTitle: "Show Molterra Reminder",
            systemImageName: "bell"
        )
    }
}
