import AppIntents
import SwiftUI

struct AssistantSheet: View {
    @Binding var answers: Onboarding
    // Onboarding and the Connect editor own their drafts. A direct edit in
    // Services or Privacy applies only to an already saved account.
    var saveToProfile = false
    @EnvironmentObject private var account: ParticipantAccount
    @State private var saving = false
    @State private var saveError: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @EnvironmentObject private var reminders: AssistantReminders
    @State private var provider = Onboarding.Assistant.siri
    @State private var checkingIn = false
    @State private var pending = false
    @State private var status: String?
    @State private var expanded = false
    private let options: [Onboarding.Assistant] = [.siri, .chatGPT, .gemini, .claude]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.subheadline.bold())
                        .frame(width: 32, height: 32).background(Color.tile, in: Circle())
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("Done")
            }.padding(.horizontal, 18).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Heading("AI check-ins")
                    Text(Onboarding.LifeArea.assistants.prompt).font(.title3).tracking(-0.35).lineSpacing(3)
                        .foregroundStyle(Color.explanation).fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: size.isAccessibilitySize ? 2 : 4), spacing: 12) {
                        ForEach(options, id: \.self) { option in
                            Button { provider = option } label: {
                                VStack(spacing: 9) {
                                    if let brand = option.brand {
                                        BrandMark(brand: brand, size: 44)
                                    } else {
                                        Image(systemName: "waveform").font(.title2.weight(.semibold))
                                            .foregroundStyle(.white).frame(width: 44, height: 44)
                                            .background(.indigo.gradient, in: RoundedRectangle(cornerRadius: 13))
                                    }
                                    Text(option.rawValue).font(.footnote.weight(.semibold))
                                        .minimumScaleFactor(0.75).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(provider == option ? Color.primary.opacity(0.065) : .clear,
                                            in: RoundedRectangle(cornerRadius: 18))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("guide-" + option.rawValue)
                                .accessibilityAddTraits(provider == option ? .isSelected : [])
                        }
                    }
                    guidance
                    controls
                    Divider()
                    activity
                    Divider()
                    shortcuts
                }.padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .tint(.primary)
        .presentationBackground(Color(uiColor: .systemBackground))
        .presentationDetents([.large])
        .task(id: phase) { if phase == .active { await reminders.refresh() } }
        .onChange(of: reminders.openReview, initial: true) {
            if reminders.openReview { reminders.openReview = false; checkingIn = true }
        }
        .sheet(isPresented: $checkingIn) {
            ShoppingSheet(area: .assistants, answers: $answers, afterAI: true)
        }
    }

    @ViewBuilder private var guidance: some View {
        VStack(alignment: .leading, spacing: 8) {
            if provider == .siri {
                Text("“Siri, check in with Molterra Data”").font(.headline)
                Text("Say this after a question to get a reminder. Your Siri conversations stay private.")
                    .foregroundStyle(Color.explanation)
            } else {
                Text("After using \(provider.rawValue)").font(.headline)
                Text("In Shortcuts, tap Automation → App → \(provider.rawValue). Select Is Closed and Run Immediately, then add AI Check-In.")
                    .foregroundStyle(Color.explanation)
                Text("This runs when you leave the app, even if you didn’t ask anything.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            DisclosureGroup("After an answer in Shortcuts", isExpanded: $expanded) {
                Text("Add AI Check-In after the assistant action in your shortcut. For example, choose Use Model with ChatGPT, then AI Check-In. Pass no text to Molterra.")
                    .foregroundStyle(Color.explanation).padding(.top, 6)
            }.font(.subheadline.weight(.medium)).padding(.top, 4)
        }
    }

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if reminders.enabled {
                Toggle("Allow check-in reminders", isOn: Binding(
                    get: { reminders.enabled }, set: { if !$0 { reminders.disable(); status = nil } }
                )).font(.headline).tint(.brandGreen)
            }
            if reminders.blocked {
                Text("Alerts are off in Settings. Check in anytime from Inbox.").font(.subheadline)
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    Link("Open notification settings", destination: url).font(.headline)
                }
            } else if !reminders.enabled {
                Action("Turn on reminders") {
                    pending = true
                    Task { await reminders.enable(); pending = false }
                }.disabled(pending)
            } else {
                Button("Send a test reminder", systemImage: "bell") {
                    pending = true
                    Task {
                        let result = await reminders.send(test: true)
                        status = result == .ready ? "Sent to iOS. Focus may delay the alert." : "Couldn’t send a reminder. Check notification settings."
                        pending = false
                    }
                }.disabled(pending).frame(minHeight: 44)
                if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
            }
            if provider != .siri || expanded { ShortcutsLink().shortcutsLinkStyle(.automaticOutline) }
            Text("Optional on this iPhone. The action takes no question or answer as input.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { checkingIn = true } label: {
                HStack {
                    Text("Check in now").font(.headline)
                    Spacer()
                    Image(systemName: "arrow.right")
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("checkInNow")
            if reminders.session.questions > 0 {
                Text(reminders.session.summary).font(.title3.bold())
                Text("Only on this iPhone until you quit or sign out. Clearing this count leaves approved categories and credits unchanged.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Clear count") { reminders.session = AssistantCheckIns() }.frame(minHeight: 44)
            }
        }
    }

    private func addShortcut() {
        guard !saving else { return }
        guard saveToProfile else { answers.turnOn(.assistants, at: Date()); return }
        guard let profile = account.profile else { saveError = AccountError.expired.localizedDescription; return }
        saving = true
        saveError = nil
        Task {
            defer { saving = false }
            do {
                try await account.save(profile.addingAssistantShortcut())
                answers.turnOn(.assistants, at: Date())
            } catch let error as AccountError {
                saveError = error.localizedDescription
            } catch {
                saveError = "Couldn’t save this shortcut. Try again."
            }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        if answers.areas[.assistants] == nil {
            Button { addShortcut() } label: {
                Label("Add shortcut", systemImage: "plus").font(.headline).frame(minHeight: 44)
            }
            if saveToProfile {
                Text("This saves the AI shortcut to your account. Assistant choices stay on this phone.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if saving { ProgressView("Saving…") }
            if let saveError { Text(saveError).font(.subheadline) }
        } else {
            DisclosureGroup("Assistants I use on this phone") {
                ForEach(Onboarding.Assistant.allCases, id: \.self) { assistant in
                    AssistantChip(assistant: assistant, assistants: Binding(
                        get: { answers.assistants },
                        set: { if $0 != answers.assistants { answers.toggle(assistant) } }
                    ))
                }
                Text("These choices stay on this phone. Set up automations in Shortcuts.").font(.footnote)
            }.font(.headline)
        }
    }
}
