import SwiftUI
import GoogleSignIn

@main
struct ConsumerApp: App {
    @UIApplicationDelegateAdaptor(ConsumerAlerts.self) private var alerts
    var body: some Scene {
        WindowGroup { Root() }
    }
}

private struct Root: View {
    @StateObject private var account = ParticipantAccount()
    @Environment(\.scenePhase) private var scenePhase
    @State private var answers = Onboarding()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var opening = !ProcessInfo.processInfo.arguments.contains("--still")
    // UI tests of the tabs pass this argument to start past sign-up.
    @State private var signedUp = false
    @State private var checkedSession = false

    var body: some View {
        ZStack {
            if signedUp {
                ParticipantHome(answers: $answers) {
                    answers = Onboarding()
                    signedUp = false
                }
            } else if opening && !reduceMotion && !voiceOver {
                OpeningLogo { opening = false }
            } else {
                OnboardingFlow(answers: $answers) { signedUp = true }
                    .onAppear { opening = false }
            }
        }
        .onChange(of: scenePhase, initial: true) {
            guard scenePhase == .active, !checkedSession else { return }
            checkedSession = true
            Task {
                if let restored = await account.resume() {
                    answers = restored
                    opening = false
                    signedUp = true
                }
            }
        }
        .environmentObject(account)
        .environmentObject(account.receipts)
        .environmentObject(AssistantReminders.shared)
        .onChange(of: scenePhase) { if scenePhase == .active { account.receipts.refresh() } }
        .disabled(account.busy)
        .overlay { if account.busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
        .onAppear {
            if account.demo && ProcessInfo.processInfo.arguments.contains("--skip-onboarding") {
                opening = false
                signedUp = true
            }
        }
        .alert("Account", isPresented: Binding(get: { account.error != nil }, set: { if !$0 { account.error = nil } })) {
            Button("OK") { account.error = nil }
        } message: { Text(account.error ?? "") }
    }
}

private struct OpeningLogo: View {
    private struct Phase {
        let scale, offset, blur: CGFloat
        let opacity: Double

        static let entering = Phase(scale: 0.96, offset: 5, blur: 4, opacity: 0)
        static let resting = Phase(scale: 1, offset: 0, blur: 0, opacity: 1)
        static let dissolving = Phase(scale: 1.035, offset: -6, blur: 9, opacity: 0)
    }

    @State private var phase = Phase.entering
    let finish: () -> Void

    var body: some View {
        Wordmark(large: true)
            .foregroundStyle(.black)
            .saturation(0).contrast(1.3)
            .lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 28)
            .compositingGroup()
            .scaleEffect(phase.scale)
            .offset(y: phase.offset)
            .blur(radius: phase.blur)
            .opacity(phase.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.ivory)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: finish)
            .task {
                do {
                    withAnimation(.smooth(duration: 0.56)) { phase = .resting }
                    try await Task.sleep(for: .seconds(2))
                    withAnimation(.easeInOut(duration: 0.68)) { phase = .dissolving }
                    // Fade the lettering almost completely before the sign-in headline appears.
                    try await Task.sleep(for: .milliseconds(530))
                    withAnimation(.easeInOut(duration: 0.52)) { finish() }
                } catch { return }
            }
    }
}

private enum SectionTab { case services, inbox, history, privacy }
private enum Detail: String, Identifiable {
    case source, study, policy, review, picture, choices, receipt
    var id: String { rawValue }
}

private struct ParticipantHome: View {
    @EnvironmentObject private var account: ParticipantAccount
    @EnvironmentObject private var receipts: ReceiptSync
    @Binding var answers: Onboarding
    @State private var draft = Onboarding()
    let deleteAccount: () -> Void
    @State private var study = SampleStudy()
    @State private var confirmDeletion = false
    @State private var tab = SectionTab.services
    @State private var detail: Detail?
    #if DEBUG
    @State private var previewReminders = ProcessInfo.processInfo.arguments.contains("--preview-reminders")
    @State private var previewConnections = ProcessInfo.processInfo.arguments.contains("--preview-connections")
    #endif
    @State private var sourceChat: Onboarding.LifeArea?
    @EnvironmentObject private var reminders: AssistantReminders
    @ObservedObject private var purchaseAlerts = AssistantReminders.purchases
    @ObservedObject private var nearby = NearbyReminder.shared
    @State private var showNearby = false
    @State private var decision: DecisionStart?
    @State private var alertSetup = false
    @State private var checkIn = false
    @State private var confirmRemoval = false
    @State private var confirmReset = false
    @Environment(\.scenePhase) private var phase
    @State private var now = Date()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var status: SampleStudy.Status { study.status(at: now) }

    private var tabs: some View {
        TabView(selection: $tab) {
            services
                .tabItem { Label("Services", systemImage: "square.grid.2x2") }.tag(SectionTab.services)
            page("Offers") { inbox }
                .tabItem { Label("Inbox", systemImage: "tray") }.tag(SectionTab.inbox)
            page("History") {
                if !account.demo && tab == .history { AccountHistory() }
                if !account.history.entries.isEmpty {
                    DecisionTimeline { decision = $0 }
                }
                if (account.demo && account.history.entries.isEmpty) || status != .empty {
                    if !account.demo { Text("Sample checkout").font(.title2.bold()) }
                    history
                }
            }
                .tabItem { Label("History", systemImage: "clock") }.tag(SectionTab.history)
            page("Privacy") { privacy }
                .tabItem { Label("Privacy", systemImage: "lock") }.tag(SectionTab.privacy)
        }
        .tint(.primary)
    }

    private var routedTabs: some View {
        tabs
        .onChange(of: nearby.review, initial: true) { presentReminder() }
        .onChange(of: showNearby) { presentReminder() }
        .sheet(isPresented: $showNearby) { NearbySheet() }
        .task(id: phase) { if phase == .active { await nearby.refresh() } }
        .onChange(of: reminders.openReview, initial: true) { presentReminder() }
        .onChange(of: purchaseAlerts.openReview, initial: true) { presentReminder() }
        .onChange(of: purchaseAlerts.remoteOffer, initial: true) { presentReminder() }
        .onChange(of: alertSetup) { presentReminder() }
        .onChange(of: decision?.id) { presentReminder() }
        .onChange(of: checkIn) { presentReminder() }
        .sheet(item: $decision) { start in DecisionSheet(start: start) }
        .sheet(isPresented: $alertSetup) { OfferAlertSetup() }
        .onChange(of: account.busy) { presentReminder() }
        .onChange(of: detail) { presentReminder() }
        .onChange(of: sourceChat) { presentReminder() }
        .sheet(isPresented: $checkIn) {
            ShoppingSheet(area: .assistants, answers: $answers, afterAI: true)
        }
        .sheet(item: $sourceChat) { area in
            if area == .assistants {
                AssistantSheet(answers: $answers, saveToProfile: account.profile != nil).presentationDragIndicator(.visible)
            } else {
                ShoppingSheet(area: area, answers: $answers).presentationDragIndicator(.visible)
            }
        }
    }

    var body: some View {
        routedTabs
        .sheet(item: $detail) { item in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        switch item {
                        case .source: source
                        case .policy: PolicyText()
                        case .picture:
                            Heading("Connections")
                            LifeAreas(answers: $draft)
                        case .choices:
                            Heading("Privacy choices")
                            PrivacyChoices(answers: $draft)
                        case .receipt:
                            Heading("Sign-up receipt")
                            ConsentReceipt(answers: answers)
                        case .study:
                            Heading("Purchase study")
                            Text("Try a fictional purchase. Only the category you choose appears on the sample receipt. You can decline without choosing anything.")
                            Terms(expires: study.expiresAt)
                            demoNotice
                        case .review:
                            if status == .pending, let expiry = study.expiresAt {
                                ReviewOffer(expires: expiry) { decision in
                                    refresh()
                                    study.decide(decision, at: now)
                                }
                            } else {
                                history
                                Action("Back to inbox") { detail = nil; tab = .inbox }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") {
                            let editing = detail == .picture || detail == .choices
                            if editing, let profile = account.profile {
                                let updated = draft
                                detail = nil
                                account.perform {
                                    let setup = try AccountSetup(first: profile.firstName, last: profile.lastName, answers: updated)
                                    try await account.save(setup)
                                    answers = updated
                                }
                            } else {
                                if editing { answers = draft }
                                detail = nil
                            }
                        }.fontWeight(.semibold)
                    }
                }
            }.tint(.primary)
        }
        #if DEBUG
        .onAppear {
            if account.demo && previewReminders {
                previewReminders = false
                showNearby = true
            } else if account.demo && previewConnections {
                previewConnections = false
                draft = answers
                detail = .picture
            }
        }
        #endif
        .task(id: tab) {
            if tab == .inbox { receipts.refresh() }
            if !account.demo && phase == .active { await account.syncStore() }
        }
        // Pairing and foreground refresh can both finish after the tab appears.
        // Keep the initial load separate so its own result can't cancel it.
        .task(id: shouldPollStore) {
            guard shouldPollStore else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                guard shouldPollStore && !Task.isCancelled else { return }
                await account.syncStore()
            }
        }
        .onChange(of: phase) { _, value in if value == .active { refresh(); Task { await account.syncStore() } } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .task(id: nextDeadline) {
            guard let deadline = nextDeadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                refresh()
            } catch { return }
        }
    }

    private var nextDeadline: Date? {
        let oldest = account.history.entries.map(\.expiry).min()
        return [oldest, studyDeadline].compactMap { $0 }.min()
    }

    private var studyDeadline: Date? {
        switch status {
        case .pending: return study.expiresAt
        case .accepted: return study.category(at: now) == nil ? nil : study.receipt?.retentionEnd
        default: return nil
        }
    }

    private func refresh() {
        now = Date()
        study.purge(at: now)
        account.cleanHistory()
    }

    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 8) {
                    Wordmark()
                    Spacer()
                    StudyTag()
                }
                Heading(title)
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 32)
        }
    }

    private var shouldPollStore: Bool {
        tab == .inbox && phase == .active && account.checkout?.linked == true
    }

    // Preserve open edits and wait for sign-in and the active sheet to finish.
    private func presentReminder() {
        guard !showNearby, detail == nil, sourceChat == nil, !account.busy, !alertSetup, decision == nil, !checkIn else { return }
        if let id = purchaseAlerts.remoteOffer {
            tab = .inbox
            account.perform {
                do {
                    let offer = try await account.openCheckout(id)
                    guard purchaseAlerts.remoteOffer == id else { return }
                    purchaseAlerts.remoteOffer = nil
                    decision = .store(offer)
                } catch AccountError.expired {
                    account.releaseSession()
                    deleteAccount()
                    throw AccountError.expired
                } catch {
                    guard purchaseAlerts.remoteOffer == id else { return }
                    purchaseAlerts.remoteOffer = nil
                    account.error = "Couldn’t open this checkout. Check your inbox for open offers."
                }
            }
        } else if nearby.review {
            nearby.review = false
            decision = .nearby
        } else if purchaseAlerts.openReview {
            purchaseAlerts.openReview = false
            if purchaseAlerts.needsInbox { tab = .inbox }
            else if let id = purchaseAlerts.receiptID {
                if let file = receipts.files.first(where: { $0.id == id }) { decision = .receipt(file) }
                else { tab = .inbox }
            } else if let rule = purchaseAlerts.openedRule { decision = .shortcut(rule) }
            else { decision = .reminder }
            purchaseAlerts.cancelAlert()
        } else if reminders.openReview {
            reminders.openReview = false
            if let rule = reminders.openedRule { decision = .shortcut(rule) }
            else { checkIn = true }
            reminders.cancelAlert()
        }
    }

    private var assistantRow: some View {
        Button { sourceChat = .assistants } label: {
            HStack(spacing: 14) {
                SourceMarks(area: .assistants)
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI check-ins").font(.headline)
                    Text(reminders.session.questions > 0 ? reminders.session.summary : "Siri & Shortcuts")
                        .font(.subheadline).foregroundStyle(Color.explanation)
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }.frame(minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("assistantHub")
    }

    private var captureRow: some View {
        Button { decision = .add } label: {
            HStack(spacing: 14) {
                Image(systemName: "plus").font(.title3.bold()).foregroundStyle(.white)
                    .frame(width: 42, height: 42).background(Color.brandGreen, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Add to your story").font(.headline)
                    Text("Screenshot, file or quick note").font(.subheadline).foregroundStyle(Color.explanation)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }.frame(minHeight: 56).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("addDecision")
    }

    private var offerRow: some View {
        Row("Offer alerts", purchaseAlerts.enabled ? "Purchase alerts on" : "Mail, Messages, Wallet and shopping apps", "bell") {
            alertSetup = true
        }.accessibilityIdentifier("offerAlerts")
    }

    private var offerSummary: String {
        let files = receipts.files.count
        let checkouts = account.checkout?.offers.count ?? 0
        let count = files + checkouts + (status == .pending ? 1 : 0)
        if count == 0 { return "You choose what to share." }
        if count == 1 {
            if files == 1 { return "1 receipt to review" }
            if checkouts == 1 { return "1 store checkout to review" }
            return "1 sample offer to review"
        }
        return "\(count) items to review"
    }

    private var services: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Wordmark()
                    Spacer(minLength: 8)
                    if typeSize <= .large { StudyTag().fixedSize(horizontal: false, vertical: true) }
                    Button { alertSetup = true } label: {
                        Image(systemName: purchaseAlerts.enabled ? "bell.fill" : "bell")
                            .font(.title3.weight(.medium))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Offer alerts")
                    .accessibilityValue(purchaseAlerts.enabled ? "Purchase alerts on" : "Purchase alerts off")
                    .accessibilityIdentifier("offerAlerts")
                }
                .padding(.trailing, -10)
                if typeSize > .large { StudyTag() }
                OfferPass(subtitle: offerSummary) { tab = .inbox }
                    .padding(.top, 22).padding(.bottom, 32)

                Text("Services").font(.title2.bold()).tracking(-0.6)
                    .accessibilityAddTraits(.isHeader).padding(.bottom, 4)
                ServiceRow(title: "Add to your story", subtitle: "Screenshot, file or note", icon: "plus.circle") {
                    decision = .add
                }.accessibilityIdentifier("addDecision")
                Divider().padding(.leading, 42)
                ServiceRow(title: "Connect", subtitle: "Stores, receipt folders and apps", icon: "link") {
                    draft = answers
                    detail = .picture
                }
                Divider().padding(.leading, 42)
                ServiceRow(title: "AI check-ins",
                           subtitle: reminders.session.questions > 0 ? reminders.session.summary : "Siri and Shortcuts",
                           icon: "bubble.left.and.bubble.right") {
                    sourceChat = .assistants
                }.accessibilityIdentifier("assistantHub")

                let favorites = Onboarding.LifeArea.allCases.filter { $0 != .assistants && answers.areas[$0] != nil }
                if !favorites.isEmpty {
                    Text("Favorites").font(.title2.bold()).tracking(-0.6)
                        .accessibilityAddTraits(.isHeader).padding(.top, 22)
                    ForEach(favorites) { area in
                        Button { sourceChat = area } label: {
                            HStack(spacing: 12) {
                                Text(area.shortTitle).font(.headline).multilineTextAlignment(.leading)
                                Spacer()
                                if !typeSize.isAccessibilitySize { SourceMarks(area: area) }
                                Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.secondary)
                            }.frame(minHeight: 58).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityHint("Start a shopping chat")
                    }
                }

                Divider().padding(.top, 16)
                studyFooter.padding(.top, 16)
            }
            .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 24)
        }
        .background(scheme == .dark ? Color(uiColor: .systemBackground) : Color.ivory)
    }

    private var studyFooter: some View {
        VStack(spacing: 4) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0))
                                                      : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Button { detail = .source } label: {
                    Text(study.linked ? "Linked sample checkout" : "Sample checkout")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("sampleCheckout")
                if !typeSize.isAccessibilitySize { Divider().frame(height: 15) }
                Button { detail = .study } label: {
                    Text("Study terms").frame(minHeight: 44).contentShape(Rectangle())
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(scheme == .dark ? Color.mint : Color.brandGreen)
            demoNotice
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private var demoNotice: some View {
        Text("The sample study stays on your phone and resets when you quit. Credits have no cash value.")
            .font(.footnote).foregroundStyle(Color.explanation)
    }

    @ViewBuilder private var source: some View {
        Heading("Sample checkout")
        Banner("Source", study.linked ? "Connected" : "Sample store", .source)
        Text("Try one fictional checkout. No merchant account, payment details or real purchases are involved.")
        if study.linked {
            Text("Disconnecting closes any open offer. You can remove an approved category separately in Privacy.")
            Action("Disconnect source", secondary: true) { study.disconnect(); detail = nil }
        } else if status == .empty {
            Action("Connect sample source") {
                refresh()
                study.connect(at: now)
                detail = nil
                tab = .inbox
            }
        } else {
            Text("This checkout is closed. Start a new demo in Privacy to try another.")
            Action("Go to privacy") { detail = nil; tab = .privacy }
        }
    }

    @ViewBuilder private var inbox: some View {
        Row("Review a purchase", "Eligible categories earn $0.25 in simulated credit", "bag") {
            decision = .reminder
        }.accessibilityIdentifier("purchaseInbox")
        Row("AI check-in", "Review a purchase after a question", "bubble.left.and.text.bubble.right") {
            checkIn = true
        }.accessibilityIdentifier("questionInbox")
        captureRow
        if !account.demo || receipts.folder != nil {
            if receipts.folder != nil { ReceiptConnection() }
            StoreConnection()
            ReceiptInbox(answers: $answers)
            if receipts.files.isEmpty && (account.checkout?.offers ?? []).isEmpty {
                Text("No receipts to review").font(.title2.bold())
                Text("New checkouts and receipts will appear here.").foregroundStyle(Color.explanation)
            }
            Button("Check for new receipts", systemImage: "arrow.clockwise") {
                receipts.refresh()
                Task { await account.syncStore() }
            }.disabled(account.checkingStore || receipts.reading)
            Row("Your sources", "Choose a folder or review your connections", "folder") { draft = answers; detail = .picture }
            Divider()
        }
        if account.demo || status != .empty {
            sampleInbox
        }
    }

    @ViewBuilder private var sampleInbox: some View {
        switch status {
        case .empty:
            Banner("Inbox", "No offers yet", .offer)
            Text("Connect a sample checkout to try your first offer.")
            Action("Try a sample offer") { detail = .source }
        case .pending:
            Banner("Purchase category", "$0.25", .offer, footnote: "Simulated USD credit")
            if let expiry = study.expiresAt {
                Label("Expires \(expiry.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                    .font(.subheadline)
            }
            Action("Review offer") { refresh(); detail = .review }
        default:
            history
        }
        Divider()
        Row("Sample checkout", study.linked ? "Connected" : "Disconnected", "bag") { detail = .source }
        demoNotice
    }

    @ViewBuilder private var history: some View {
        if let receipt = study.receipt {
            Banner(receipt.accepted ? "Category approved" : "Offer declined",
                   SampleStudy.amount(receipt.participantCents), .history, footnote: "Simulated USD credit")
            Text("Decision receipt").font(.title2.bold())
            VStack(spacing: 0) {
                Fact("Decision", receipt.accepted ? "Accepted" : "Declined")
                Fact("Recorded", receipt.decidedAt.formatted(date: .abbreviated, time: .shortened))
                if receipt.accepted {
                    Fact("Category", study.category(at: now)?.rawValue ?? "Removed")
                    Fact("Recipient", "Molterra")
                    if study.category(at: now) != nil {
                        Fact("Demo limit", receipt.retentionEnd.formatted(date: .abbreviated, time: .shortened))
                    }
                } else {
                    Fact("Category", "Withheld")
                }
            }
            Text("No purchase left your phone. This receipt and credit are simulated.").font(.footnote)
        } else if status == .expired || status == .withdrawn {
            Heading(status == .expired ? "Offer expired" : "Offer withdrawn")
            Text("This offer closed without a decision. No category or credit was recorded.")
        } else {
            Banner("Simulated credits", "$0.00", .history)
            Text("After you accept or decline an offer, your receipt will appear here.")
            Action("View inbox") { tab = .inbox }
        }
    }

    @ViewBuilder private var privacy: some View {
        Banner("Sample category", study.category(at: now)?.rawValue ?? "None", .privacy)
        if study.category(at: now) != nil {
            Action("Remove category", secondary: true) { confirmRemoval = true }
                .confirmationDialog("Remove your sample category?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) { study.removeCategory() }
                } message: { Text("Your decision and simulated credit stay in History.") }
        }
        Row("Sample checkout", study.linked ? "Connected" : "Disconnected", "bag") { detail = .source }
        assistantRow
        offerRow
        Row("Receipt reminders", nearby.status, "location") {
            showNearby = true
        }
        Row("Study terms", "Purchase category only", "doc.text") { detail = .study }
        Row("Privacy policy", "How we handle your data", "hand.raised") { detail = .policy }
        Row("Your sources", answers.picture, "circle.grid.2x2") { draft = answers; detail = .picture }
        Row("Privacy choices", answers.preciseLocation
            ? "Reward program, saved location preference and analytics"
            : "Reward program and analytics", "checklist") { draft = answers; detail = .choices }
        Row("Sign-up receipt", "Your answers and choices", "doc.plaintext") { detail = .receipt }
        demoNotice
        Action("Reset demo", secondary: true) { confirmReset = true }
            .confirmationDialog("Clear the sample offer, decision and credit?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    if account.demo {
                        reminders.reset()
                        purchaseAlerts.reset()
                        nearby.cancel()
                        account.cleanHistory(clear: true)
                    }
                    study = SampleStudy()
                    tab = .services
                }
            }
        if !account.demo {
            if account.profile != nil {
                Toggle("Stay signed in on this iPhone", isOn: Binding(get: { account.remembered }, set: account.remember))
                    .tint(.brandGreen)
                Text("Use the remaining session on this device for up to 30 days.").font(.footnote).foregroundStyle(.secondary)
            }
            Action("Sign out", secondary: true) {
                account.perform { try await account.end(erase: false); deleteAccount() }
            }
        }
        Action("Delete my account and answers", secondary: true) { confirmDeletion = true }
            .confirmationDialog("Delete your account and answers?", isPresented: $confirmDeletion, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    account.perform { try await account.end(erase: true); deleteAccount() }
                }
            } message: { Text("This removes your setup and shared categories. Molterra keeps required accounting records. This cannot be undone.") }
    }
}

/// Fetch when the tab opens. A missing connection must never look like a zero balance.
private struct AccountHistory: View {
    @EnvironmentObject private var account: ParticipantAccount
    @State private var ledger: AccountAPI.Ledger?
    @State private var problem: String?
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let ledger {
                Banner("Account credits", SampleStudy.amount(ledger.balanceCents), .history,
                       footnote: "Simulated USD · No cash value")
                if ledger.credits.isEmpty {
                    Text("Credits from categories you share will appear here.")
                } else {
                    ForEach(ledger.credits, id: \.offerId) { credit in
                        Fact(credit.recordedAt.formatted(date: .abbreviated, time: .shortened),
                             "+" + SampleStudy.amount(credit.amountCents))
                    }
                    Text("Credits stay in History after shared categories expire.").font(.footnote)
                }
            } else if let problem {
                Text(problem)
                Action("Try again", secondary: true) { attempt += 1 }
            } else {
                ProgressView("Loading account credits…")
            }
        }
        .task(id: attempt) {
            problem = nil
            do { ledger = try await account.ledger() }
            catch is CancellationError {}
            catch AccountError.expired { problem = AccountError.expired.localizedDescription }
            catch { problem = "Couldn’t load account credits." }
        }
    }
}
