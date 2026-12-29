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
            case .appleModel: Image(systemName: "iphone").font(.title2).frame(width: 38, height: 38)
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
                if let attribution = point.source.attribution {
                    Text(attribution).font(.subheadline).foregroundStyle(.secondary)
                }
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

private final class RulePreview: ObservableObject {
    @Published var start: DecisionStart?
}

struct OfferAlertSetup: View {
    @ObservedObject private var alerts = AssistantReminders.purchases
    @EnvironmentObject private var reminders: AssistantReminders
    @StateObject private var preview = RulePreview()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var pending = false
    @State private var message: String?

    private var leaveSetup: Bool {
        preview.start == nil && (alerts.openReview || alerts.remoteOffer != nil || reminders.openReview)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Heading("Offer alerts")
                    Text("Choose when to check in. You can review a purchase for $0.25 in simulated credit with or without alerts.")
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
                    Text("Shortcuts").font(.title2.bold()).tracking(-0.5)
                    Text("Set up each rule once in Shortcuts. Molterra gets only the label you choose.")
                        .foregroundStyle(Color.explanation)
                    VStack(spacing: 0) {
                        NavigationLink {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 20) {
                                    Heading("App notifications")
                                    Text("On iOS 27, choose a rule for each app. A filter keeps unrelated alerts out.")
                                        .foregroundStyle(Color.explanation)
                                    ForEach(PurchaseGuide.notifications, id: \.rule) { guide in
                                        guide.row
                                        Divider()
                                    }
                                }.padding(22)
                            }
                        } label: {
                            PurchaseGuide.label("App notifications", "Bookings, orders and more on iOS 27.", "app.badge")
                        }.buttonStyle(.plain).accessibilityIdentifier("appNotificationRules")
                        Divider().padding(.leading, 48)
                        ForEach(PurchaseGuide.options, id: \.rule) { guide in
                            guide.row
                            if guide.rule != .screenshot { Divider().padding(.leading, 48) }
                        }
                    }
                    Divider()
                    Text("When you return").font(.headline)
                    Text("We also check your paired store and chosen receipt folder when you come back. Alerts are optional. All offers are available in Inbox.")
                        .foregroundStyle(Color.explanation)
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toolbar { Button("Done") { dismiss() } }
            .disabled(pending)
        }.tint(.primary)
        .environmentObject(preview)
        .sheet(item: $preview.start) { DecisionSheet(start: $0) }
        // Respect an open edit. After dismissal the home screen drains the
        // queued tap, including an AI alert opened from the Shortcuts app.
        .onChange(of: leaveSetup, initial: true) { if leaveSetup { dismiss() } }
        .task(id: phase) { if phase == .active { await alerts.refresh() } }
    }
}

struct RuleSteps: View {
    let trigger: String
    let rule: ShortcutRule

    static var hasNotificationTrigger: Bool {
        if #available(iOS 27, *) { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let name = ShortcutRule.caseDisplayRepresentations[rule]?.title {
                let action = "Molterra Data → " + (rule.preset ?? "Remind Me After → \(String(localized: name))")
                if rule.needsNewTrigger && !Self.hasNotificationTrigger {
                    Label("Setup preview · Requires iOS 27", systemImage: "info.circle").font(.subheadline.weight(.medium))
                }
                if rule.needsNewTrigger || Self.hasNotificationTrigger {
                    step(1, "Create a shortcut with \(action).")
                    step(2, "Tap Edit → Automation → \(trigger).")
                    step(3, "Choose Run Immediately if available, then save.")
                } else {
                    step(1, "In Shortcuts, tap Automation → + → \(trigger).")
                    step(2, "Choose Run Immediately, then tap Next.")
                    if rule.preset != nil {
                        step(3, "Choose \(action) and save.")
                    } else {
                        step(3, "Tap New Blank Automation and add Molterra Data → Remind Me After.")
                        step(4, "Set the rule to \(String(localized: name)), then tap Done.")
                    }
                }
            }
        }.padding(.vertical, 6)
    }

    private func step(_ n: Int, _ line: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(String(n)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(Color.brandGreen)
            Text(line).foregroundStyle(Color.explanation).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PurchaseGuide: View {
    let rule: ShortcutRule
    let title, subtitle, symbol, trigger: String
    @ObservedObject private var alerts = AssistantReminders.purchases
    @EnvironmentObject private var preview: RulePreview
    @State private var status: String?

    static var options: [Self] {
        [
            Self(rule: .bookingEmail, title: "Hotel reservations", subtitle: "Review a booking from Mail.", symbol: "bed.double",
                 trigger: "Email. Pick a hotel sender and set Subject Contains to “reservation confirmed”"),
            Self(rule: .receiptEmail, title: "Receipt emails", subtitle: "Check in after a receipt arrives.", symbol: "envelope",
                 trigger: "Email. Pick a store sender and set Subject Contains to “receipt”"),
            Self(rule: .message, title: "Messages", subtitle: "Choose a store’s confirmation texts.", symbol: "message",
                 trigger: "Message. Choose a store sender and set Message Contains to “order confirmed”"),
            Self(rule: .wallet, title: "Wallet", subtitle: "Get a reminder after a card tap.", symbol: "creditcard",
                 trigger: "Transaction. Choose a supported Wallet card"),
            Self(rule: .shoppingApp, title: "Shopping apps", subtitle: "Check in when you leave a store app.", symbol: "bag",
                 trigger: "App. Choose a shopping app and select Is Closed"),
            Self(rule: .screenshot, title: "Screenshots", subtitle: "Choose a picture after saving it on iOS 27.", symbol: "photo",
                 trigger: "Screenshot → Photos")
        ]
    }

    static var notifications: [Self] {
        [
            Self(rule: .hotelAlert, title: "Hotel booking", subtitle: "After a reservation is confirmed.", symbol: "bed.double",
                 trigger: "Notification → your hotel app. Add Filter → Message, matching “reservation confirmed”"),
            Self(rule: .orderAlert, title: "Shopping", subtitle: "When a shop confirms your order.", symbol: "bag",
                 trigger: "Notification → your store app. Add Filter → Title, matching “order confirmed”"),
            Self(rule: .rideAlert, title: "Rides", subtitle: "When a ride ends.", symbol: "car",
                 trigger: "Notification → your ride app. Add Filter → Message, matching “trip complete”"),
            Self(rule: .flightAlert, title: "Flights", subtitle: "When an airline issues your ticket.", symbol: "airplane",
                 trigger: "Notification → your airline app. Add Filter → Message, matching “ticket issued”"),
            Self(rule: .renewalAlert, title: "Subscriptions", subtitle: "When a plan renews.", symbol: "repeat",
                 trigger: "Notification → your subscription app. Add Filter → Message, matching “renewed”"),
            Self(rule: .otherAlert, title: "Other purchases", subtitle: "Choose a phrase your app uses.", symbol: "app.badge",
                 trigger: "Notification → your merchant app. Add Filter → Title, Subtitle or Message and match a purchase phrase")
        ]
    }

    var row: some View {
        NavigationLink { self } label: {
            Self.label(title, subtitle, symbol)
        }.buttonStyle(.plain).accessibilityIdentifier("guide-" + rule.rawValue)
    }

    static func label(_ title: String, _ subtitle: String, _ symbol: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).foregroundStyle(Color.brandGreen).frame(width: 34).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
        }.multilineTextAlignment(.leading).padding(.vertical, 13).contentShape(Rectangle())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Heading(title)
                Text("Your message, card details and other notifications stay private.").foregroundStyle(Color.explanation)
                RuleSteps(trigger: trigger, rule: rule)
                if rule.draft.source == .notification {
                    Text("Match the wording your app actually uses. Skip sensitive alerts and never choose Molterra itself.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if rule == .screenshot {
                    Text(rule.explanation).font(.footnote).foregroundStyle(.secondary)
                }
                ShortcutsLink().shortcutsLinkStyle(.automaticOutline)
                if alerts.enabled && !alerts.blocked {
                    Button("Try this alert", systemImage: "bell") {
                        Task {
                            let result = await alerts.send(test: true, rule: rule)
                            status = result == .ready ? "Sent to iOS. Focus may delay delivery." : "Check notification settings."
                        }
                    }.frame(minHeight: 44)
                    if let status { Text(status).font(.footnote) }
                } else {
                    if alerts.blocked, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        Link("Open notification settings", destination: url)
                    } else {
                        Action("Turn on purchase alerts") { Task { await alerts.enable() } }
                    }
                }
                Divider()
                Button("Review now") { preview.start = .shortcut(rule) }.font(.headline).frame(minHeight: 44)
                    .accessibilityIdentifier("reviewRule")
                Text("Reviewing now works without a shortcut. Nothing is saved until you decide.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct StorePushControl: View {
    @EnvironmentObject private var account: ParticipantAccount
    @State private var confirm = false
    var body: some View {
        if let active = account.checkout?.alerts {
            if active && account.checkout?.thisPhone != true {
                Button("Move alerts to this iPhone") { confirm = true }
                    .disabled(account.pairing)
            }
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
