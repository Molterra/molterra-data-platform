import SwiftUI
import UserNotifications

/// These examples are local shortcuts for a self-report. No provider receives a request.
struct SourceExample: Identifiable {
    let brand: BrandMark.Brand
    let name: String
    let starter: String
    var id: String { brand.rawValue }

    init(_ brand: BrandMark.Brand, _ name: String, _ starter: String) {
        self.brand = brand
        self.name = name
        self.starter = starter
    }
}

extension Onboarding.LifeArea {
    var examples: [SourceExample] {
        switch self {
        case .purchases:
            return [.init(.amazon, "Amazon", "I order from Amazon, mostly "),
                    .init(.instacart, "Instacart", "I get groceries on Instacart"),
                    .init(.doorDash, "DoorDash", "I order dinner on DoorDash")]
        case .rides:
            return [.init(.uber, "Uber", "I take Uber rides"), .init(.lyft, "Lyft", "I take Lyft rides"),
                    .init(.delta, "Delta", "I book flights on Delta")]
        case .assistants:
            return [.init(.chatGPT, "ChatGPT", "I pay for ChatGPT"), .init(.claude, "Claude", "I subscribe to Claude"),
                    .init(.gemini, "Gemini", "I have a Gemini subscription")]
        case .places:
            return [.init(.starbucks, "Starbucks", "I get coffee at Starbucks"),
                    .init(.wholeFoods, "Whole Foods", "I buy groceries at Whole Foods"),
                    .init(.chipotle, "Chipotle", "I get lunch at Chipotle")]
        case .bills:
            return [.init(.netflix, "Netflix", "I pay for Netflix"), .init(.spotify, "Spotify", "I subscribe to Spotify"),
                    .init(.disney, "Disney+", "I have a Disney+ subscription")]
        case .merchants:
            return [.init(.target, "Target", "I shop at Target for "), .init(.walmart, "Walmart", "At Walmart I buy "),
                    .init(.costco, "Costco", "I go to Costco for ")]
        }
    }
}

struct SourceMarks: View {
    let area: Onboarding.LifeArea
    var body: some View {
        HStack(spacing: 3) {
            ForEach(area.examples) { example in
                BrandMark(brand: example.brand, size: 30)
            }
        }.accessibilityHidden(true)
    }
}

struct LifeAreas: View {
    @Binding var answers: Onboarding
    private struct Destination: Identifiable {
        let area: Onboarding.LifeArea
        let generalChat: Bool
        var id: String { area.rawValue }
    }

    @EnvironmentObject private var account: ParticipantAccount
    @EnvironmentObject private var receipts: ReceiptSync
    @State private var chat: Destination?
    @State private var setup: Setup?
    @State private var reviewingVisit = false
    @ObservedObject private var nearby = NearbyReminder.shared
    @Environment(\.scenePhase) private var phase

    private enum Setup: String, Identifiable {
        case store, pair, files, assistant, shortcut, nearby
        var id: String { rawValue }
    }
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme

    private var allAdded: Bool { answers.areas.count == Onboarding.LifeArea.allCases.count }
    private var accent: Color { scheme == .dark ? .mint : .brandGreen }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Choose how you’d like to find offers. You decide what to share each time.")
                .font(.body).foregroundStyle(Color.explanation).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            channel(.store, "Store account", account.checkout?.linked == true
                ? "Connected · Checkouts go to Inbox"
                : account.demo ? "Try a sample checkout." : "Get offers after eligible checkouts.") {
                symbol("bag.fill", color: .brandGreen)
            }
            channel(.files, "Receipt folder", receipts.folder != nil
                ? "Connected · \(receipts.files.count) to review" : "Check Files when you return.") {
                symbol("icloud.fill", color: .blue)
            }
            channel(.assistant, "AI check-ins", "Link an AI answer to a purchase.") {
                marks([.chatGPT, .gemini])
            }
            channel(.nearby, "Nearby shops", nearby.scheduled
                ? "One reminder scheduled" : "Get a reminder when you leave.") {
                marks([.chipotle, .starbucks])
            }
            channel(.shortcut, "Mail, Wallet & apps", "Choose a ready-made shortcut.") {
                symbol("bolt.fill", color: .indigo)
            }
            Button { chat = Destination(area: .purchases, generalChat: true) } label: {
                HStack(spacing: 12) {
                    Image("MolterraMark").resizable().frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                    Text("Where do you shop?").font(.body.weight(.medium)).tracking(-0.3)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(Color.brandGreen, in: Circle())
                }.padding(.leading, 16).padding(.trailing, 11).padding(.vertical, 11)
                    .background(Color.tile, in: RoundedRectangle(cornerRadius: 28))
            }.buttonStyle(.plain).padding(.top, 24).accessibilityIdentifier("shoppingChat")
                .accessibilityHint("Open shopping chat. You review each category before sharing.")
            ReceiptInbox(answers: $answers)
            Text("Favorites").font(.title2.bold()).tracking(-0.5).padding(.top, 32)
            Text("Pin a shopping topic to Services for quick access.").font(.subheadline)
                .foregroundStyle(Color.explanation).padding(.top, 4)
            HStack {
                Text(answers.picture).font(.subheadline.weight(.medium)).foregroundStyle(Color.explanation)
                    .accessibilityIdentifier("picture")
                Spacer(minLength: 8)
                Button(allAdded ? "Remove all" : "Add all") {
                    answers.setAllSources(!allAdded, at: Date())
                }
                .buttonStyle(.plain).font(.subheadline.bold()).foregroundStyle(accent)
                .frame(minWidth: 58, minHeight: 44)
            }.padding(.top, 4)
            ForEach([Onboarding.LifeArea.assistants] + Onboarding.LifeArea.allCases.filter { $0 != .assistants }) { area in
                Divider()
                source(area)
            }
            Divider()
            Text("Favorites only open a conversation. They don’t link accounts.")
                .font(.footnote).foregroundStyle(Color.explanation).padding(.top, 14)
        }
        .task(id: phase) {
            if phase == .active { await nearby.refresh(); await account.syncStore() }
        }
        .sheet(isPresented: $reviewingVisit) { DecisionSheet(start: .nearby) }
        .onChange(of: nearby.review, initial: true) { openVisit() }
        .onChange(of: setup) { openVisit() }
        .onChange(of: chat?.id) { openVisit() }
        .sheet(item: $setup, onDismiss: { updatePermissions() }) { item in
            switch item {
            case .assistant: AssistantSheet(answers: $answers)
            case .shortcut: OfferAlertSetup()
            case .nearby: NearbySheet(zip: answers.zip)
            case .pair: PairingSheet()
            case .store: SourceSetup(store: true)
            case .files: SourceSetup(store: false)
            }
        }
        .sheet(item: $chat) { destination in
            if destination.area == .assistants {
                AssistantSheet(answers: $answers).presentationDragIndicator(.visible)
            } else {
                ShoppingSheet(area: destination.area, answers: $answers, generalChat: destination.generalChat)
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private func openVisit() {
        guard nearby.review, setup == nil, chat == nil, !reviewingVisit else { return }
        nearby.review = false
        reviewingVisit = true
    }

    private func updatePermissions() {
        Task {
            answers.location = PermissionPrompts.currentLocation
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: answers.notifications = .allowed
            case .denied: answers.notifications = .denied
            default: answers.notifications = .notAsked
            }
        }
    }

    private func symbol(_ name: String, color: Color) -> some View {
        Image(systemName: name).font(.title3.weight(.semibold)).foregroundStyle(color)
            .frame(width: 42, height: 42).background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
    }

    private func marks(_ brands: [BrandMark.Brand]) -> some View {
        HStack(spacing: -5) {
            ForEach(brands, id: \.self) { brand in
                BrandMark(brand: brand, size: 30)
                    .background(RoundedRectangle(cornerRadius: 10).stroke(Color(uiColor: .systemBackground), lineWidth: 5))
            }
        }
    }

    private func channel<Mark: View>(_ item: Setup, _ title: String, _ hint: String,
                                     @ViewBuilder mark: () -> Mark) -> some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                              : AnyLayout(HStackLayout(spacing: 14))
        return VStack(spacing: 0) {
            Button {
                let readyToPair = item == .store && !account.demo && account.checkout?.available == true
                    && account.checkout?.linked == false
                setup = readyToPair ? .pair : item
            } label: {
                HStack(spacing: 8) {
                    layout {
                        mark().frame(width: 54).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(.headline).tracking(-0.35)
                            Text(hint).font(.subheadline).foregroundStyle(Color.explanation)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                }.padding(.vertical, 16).multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("connect-" + item.rawValue)
            Divider().padding(.leading, size.isAccessibilitySize ? 0 : 68)
        }
    }

    private func source(_ area: Onboarding.LifeArea) -> some View {
        let added = answers.areas[area] != nil
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
                                              : AnyLayout(HStackLayout(spacing: 12))
        return HStack(spacing: 4) {
            Button { chat = Destination(area: area, generalChat: false) } label: {
                layout {
                    SourceMarks(area: area)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(area.shortTitle).font(.body.weight(.semibold)).tracking(-0.3)
                            .fixedSize(horizontal: false, vertical: true)
                        if area == .assistants {
                            Text("Siri & Shortcuts").font(.footnote).foregroundStyle(Color.explanation)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(area.shortTitle)
            .accessibilityValue(answers.status(of: area))
            .accessibilityHint(area == .assistants ? "Set up reminders with Siri and Shortcuts" : "Open chat or scan a picture").accessibilityIdentifier(area.rawValue)
            Button {
                if added { answers.turnOff(area) } else { answers.turnOn(area, at: Date()) }
            } label: {
                Image(systemName: added ? "checkmark" : "plus").font(.system(size: 16, weight: .bold))
                    .foregroundStyle(added ? Color.white : .primary)
                    .frame(width: 29, height: 29)
                    .background(added ? Color.brandGreen : Color.primary.opacity(0.06), in: Circle())
                    .frame(width: 44, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel((added ? "Remove " : "Add ") + area.shortTitle)
            .accessibilityIdentifier("toggle-" + area.rawValue)
        }.padding(.vertical, size.isAccessibilitySize ? 12 : 2)
    }
}
