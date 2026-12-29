import AppIntents
import SwiftUI

struct DecisionMark: View {
    let source: DecisionSource
    let topic: DecisionTopic

    var body: some View {
        Group {
            switch source {
            case .chatGPT: BrandMark(brand: .chatGPT, size: 38)
            case .gemini: BrandMark(brand: .gemini, size: 38)
            case .claude: BrandMark(brand: .claude, size: 38)
            default:
                Image(systemName: source == .email ? "envelope.fill" : topic.icon)
                    .foregroundStyle(Color.brandGreen).frame(width: 38, height: 38)
                    .background(Color.paleGreen, in: Circle())
            }
        }.accessibilityHidden(true)
    }
}

struct DecisionTrail: View {
    let entry: DecisionHistory.Entry
    let entries: [DecisionHistory.Entry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(entry.topic.rawValue).font(.title2.bold()).tracking(-0.6)
            if let earlier = entries.first(where: { $0.id == entry.related }) {
                step(earlier)
                Rectangle().fill(Color.secondary.opacity(0.45)).frame(width: 1.5, height: 18).padding(.leading, 18)
            }
            step(entry)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func step(_ point: DecisionHistory.Entry) -> some View {
        HStack(spacing: 12) {
            DecisionMark(source: point.source, topic: point.topic)
            VStack(alignment: .leading, spacing: 4) {
                Text(point.source.rawValue + " · " + point.step.rawValue).font(.headline)
                Text(point.saved.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline).foregroundStyle(.secondary)
                if point.offer != nil {
                    Text("+\(SampleStudy.amount(SampleStudy.rewardCents)) simulated").font(.subheadline.weight(.medium))
                }
            }
        }.accessibilityElement(children: .combine)
    }
}

struct DecisionTimeline: View {
    @EnvironmentObject private var account: ParticipantAccount
    let open: (DecisionStart) -> Void
    @State private var deleting = false

    var body: some View {
        let entries = account.history.entries
        let linked = Set(entries.compactMap(\.related))
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Private history", systemImage: "lock.fill").font(.headline)
                Spacer()
                Button("Clear") { deleting = true }.frame(minHeight: 44)
            }
            Text(account.history.persistent ? "Saved here for 30 days. Clearing these steps leaves your account credits unchanged." :
                 "On this iPhone until you quit or sign out.").font(.subheadline).foregroundStyle(.secondary)
            ForEach(entries.filter { !linked.contains($0.id) }) { entry in
                Divider()
                HStack(alignment: .top) {
                    DecisionTrail(entry: entry, entries: entries)
                    Menu {
                        if let link = entry.related {
                            Button("Remove research", role: .destructive) { account.cleanHistory(removing: link) }
                        }
                        Button("Remove " + entry.step.rawValue.lowercased(), role: .destructive) {
                            account.cleanHistory(removing: entry.id)
                        }
                    } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                        .accessibilityLabel("Manage " + entry.topic.rawValue)
                }
                if entry.step == .research {
                    Button("Add a purchase", systemImage: "plus") { open(.followUp(entry)) }
                        .font(.headline).frame(minHeight: 44)
                }
            }
        }
        .confirmationDialog("Clear your private history on this phone?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Clear history", role: .destructive) { account.cleanHistory(clear: true) }
        } message: { Text("This leaves shared categories and your account credits unchanged.") }
    }
}

struct OfferAlertSetup: View {
    @ObservedObject private var alerts = AssistantReminders.purchases
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var pending = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Heading("Offer alerts")
                    Text("Tap an alert to review one category for $0.25 in simulated credit. You decide what to share.")
                        .font(.title3).foregroundStyle(Color.explanation)
                    if alerts.enabled {
                        Toggle("Local purchase alerts", isOn: Binding(get: { alerts.enabled }, set: { if !$0 { alerts.disable(); message = nil } }))
                            .font(.headline).tint(.brandGreen)
                    }
                    if alerts.blocked {
                        Text("Review offers in Inbox or allow notifications in Settings.")
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            Link("Open Settings", destination: url)
                        }
                    } else if !alerts.enabled {
                        Action("Turn on purchase alerts") {
                            pending = true
                            Task { await alerts.enable(); pending = false }
                        }
                    } else {
                        Button("Try an alert", systemImage: "bell.badge") {
                            pending = true
                            Task {
                                let result = await alerts.send(test: true)
                                message = result == .ready ? "Sent to iOS. Focus may delay delivery." : "Check notification settings and try again."
                                pending = false
                            }
                        }.frame(minHeight: 44)
                        if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                    }
                    Divider()
                    StorePushControl()
                    Text("After an email or a tap").font(.title2.bold()).tracking(-0.5)
                    Text("Set up one rule in Shortcuts to get a reminder even when Molterra is closed.")
                    Label("Choose Automation → Email and filter by sender or subject, like “booking confirmation”.", systemImage: "envelope")
                    Label("Or choose Transaction and pick a supported Wallet card.", systemImage: "creditcard")
                    Text("Select Run Immediately, then add Purchase Check-In. The action takes no email or payment details.")
                    ShortcutsLink().shortcutsLinkStyle(.automaticOutline)
                    Divider()
                    Text("When you return").font(.headline)
                    Text("We also check your paired store and chosen receipt folder when you come back. Alerts are optional. All offers are available in Inbox.")
                        .foregroundStyle(Color.explanation)
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toolbar { Button("Done") { dismiss() } }
            .disabled(pending)
        }.tint(.primary)
        .task(id: phase) { if phase == .active { await alerts.refresh() } }
    }
}

struct StorePushControl: View {
    @EnvironmentObject private var account: ParticipantAccount
    @State private var confirm = false
    var body: some View {
        if let active = account.checkout?.alerts {
            Button {
                if active { account.perform { try await account.changeCheckoutAlerts(enabled: false) } }
                else { confirm = true }
            } label: {
                Label(active ? "Turn off store push alerts" : "Notify me after checkout",
                      systemImage: active ? "bell.slash" : "bell.badge")
                    .font(.headline).frame(minHeight: 44).multilineTextAlignment(.leading)
            }
            .disabled(account.pairing)
            .confirmationDialog("Get checkout offers when Molterra is closed?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Allow store alerts on this iPhone") { account.perform { try await account.changeCheckoutAlerts(enabled: true) } }
            } message: {
                Text("Molterra keeps an Apple push token for this store link for up to 30 days to send offer alerts through Apple. This replaces any previous phone. Turn off in Offer alerts anytime. Rewards are the same either way.")
            }
        }
    }
}
