import AppIntents
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum DecisionStart: Identifiable {
    case shortcut(ShortcutRule), nearby, sampleVisit
    case add, reminder, research, receipt(LocalReceipt), store(ShoppingOffer), followUp(DecisionHistory.Entry)
    var fromShop: Bool {
        switch self {
        case .nearby, .sampleVisit: return true
        default: return false
        }
    }
    var id: String {
        switch self {
        case .shortcut(let rule): return "rule-" + rule.rawValue
        case .nearby: return "nearby"
        case .sampleVisit: return "sampleVisit"
        case .add: return "add"
        case .reminder: return "reminder"
        case .research: return "research"
        case .receipt: return "receipt"
        case .store: return "store"
        case .followUp: return "followUp"
        }
    }
}

struct DecisionSheet: View {
    let start: DecisionStart
    @EnvironmentObject private var account: ParticipantAccount
    @EnvironmentObject private var receipts: ReceiptSync
    @Environment(\.dismiss) private var dismiss
    @State private var draft = DecisionDraft()
    @State private var note = ""
    @State private var photo: PhotosPickerItem?
    @State private var importing = false
    @State private var working = false
    @State private var error: String?
    @State private var offer: ShoppingOffer?
    @State private var completed = false
    @State private var editing = false
    @State private var storageFailed = false
    @State private var submissionUncertain = false
    @State private var initialized = false
    @FocusState private var typing: Bool

    private var store: ShoppingOffer? {
        if case .store(let quote) = start { return quote }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if completed { result }
                    else if let offer, let topic = draft.topic { review(offer, topic) }
                    else if editing { details }
                    else { capture }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle").font(.subheadline)
                            .foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                    if working { ProgressView("One moment…") }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !completed && !submissionUncertain && (offer != nil || (editing && store == nil)) {
                        Button {
                            error = nil
                            if offer != nil { offer = nil } else { editing = false; draft = DecisionDraft() }
                        } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Back")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .disabled(working)
        }
        .interactiveDismissDisabled(working)
        .tint(.primary)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            switch start {
            case .shortcut(let rule):
                if rule != .screenshot { prepare(rule.draft) }
            case .nearby, .sampleVisit:
                // Only the explicit demo supplies a sample. A possible visit says
                // nothing about whether there was a purchase or its category.
                prepare(.init(topic: start.id == "sampleVisit" ? .food : nil, source: .store, step: .purchase))
            case .add: break
            case .receipt(let file): prepare(file.draft)
            case .store: prepare(.init(source: .store, step: .purchase))
            case .reminder: prepare(.init(source: .other, step: .purchase))
            case .research: prepare(.init(source: .other, step: .research))
            case .followUp(let point):
                prepare(.init(topic: point.topic, source: .personal, step: .purchase))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image, .pdf, .plainText]) { result in
            guard case .success(let file) = result else { return }
            read { try await ReceiptFolder.importOne(file) }
        }
        .onChange(of: photo) {
            guard let selection = photo else { return }
            read {
                guard let data = try await selection.loadTransferable(type: Data.self) else { throw AccountError.invalid }
                return try await ReceiptFolder.interpret(data)
            }
        }
    }

    private func prepare(_ input: DecisionDraft) {
        draft = input
        error = nil
        note = ""
        typing = false
        editing = true
    }

    private func read(_ operation: @escaping () async throws -> DecisionDraft) {
        error = nil
        working = true
        Task {
            defer { working = false; photo = nil }
            do { prepare(try await operation()) }
            catch { self.error = "Couldn’t read that item. Try a file up to 8 MB or choose a topic yourself." }
        }
    }

    private var inputs: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Photos", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 52)
            }.accessibilityLabel("Choose a screenshot or photo")
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 15))
            Button { importing = true } label: {
                Label("Files", systemImage: "folder").frame(maxWidth: .infinity, minHeight: 52)
            }.background(Color.tile, in: RoundedRectangle(cornerRadius: 15))
        }.font(.headline)
    }

    @ViewBuilder private var capture: some View {
        Heading("What caught your eye?")
        if case .shortcut(.screenshot) = start {
            Text(ShortcutRule.screenshot.explanation).foregroundStyle(Color.explanation).font(.title3)
        } else {
            Text("Pick a screenshot, confirmation or receipt. We’ll suggest a topic on this iPhone.")
                .foregroundStyle(Color.explanation).font(.title3)
        }
        inputs
        Divider()
        Text("Or tell us in a few words").font(.headline)
        TextField("I’m comparing hotels in Chicago", text: $note, axis: .vertical)
            .focused($typing).lineLimit(2...4).padding(16)
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 16))
            .onChange(of: note) { if note.count > 500 { note = String(note.prefix(500)) } }
        Action(note.isEmpty ? "Choose a topic" : "Continue") {
            var choice = DecisionDraft.suggest(note)
            if choice.source == .other { choice.source = .personal }
            prepare(choice)
        }
        Label("Your words and files stay on this iPhone.", systemImage: "lock.fill")
            .font(.footnote).foregroundStyle(.secondary)
        if account.demo {
            Divider()
            let researched = !account.history.matches(.hotels, at: Date()).isEmpty
            Button(researched ? "Try a hotel confirmation" : "Try a hotel search", systemImage: "bed.double") {
                let sample = researched ? "Inbox • Your Marriott reservation is confirmed" : "ChatGPT • What hotel should I stay at?"
                prepare(.suggest(sample))
            }.font(.headline).frame(minHeight: 44).accessibilityIdentifier("tryHotel")
        }
    }

    @ViewBuilder private var details: some View {
        let buying = draft.step == .purchase
        Heading(buying ? "What did you buy?" : draft.step == .research ? "What did you explore?" : "What happened?")
        if start.fromShop && draft.fingerprint == nil {
            Text(start.id == "sampleVisit" ? "Example after a stop at a café. Choose a receipt or review Dining." :
                    "Only continue if you made a purchase. You can use a receipt or pick a category.")
                .foregroundStyle(Color.explanation)
            inputs
        }
        if case .shortcut(let rule) = start, draft.source == rule.draft.source,
           draft.step == rule.draft.step, draft.fingerprint == nil {
            Text(rule.explanation).foregroundStyle(Color.explanation)
        }
        if store == nil {
            Picker("What happened?", selection: $draft.step) {
                ForEach(DecisionDraft.Step.allCases, id: \.self) { step in Text(step.rawValue).tag(Optional(step)) }
            }.pickerStyle(.segmented)
                .onChange(of: draft.step) { draft.related = nil; error = nil }
            if draft.step == nil { Text("Choose research or purchase above.").font(.subheadline).foregroundStyle(.secondary) }
        }
        if draft.topic == nil {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 124))], spacing: 8) {
                ForEach(quickTopics, id: \.self) { topic in
                    Button {
                        draft.topic = topic
                        if buying && account.history.matches(topic, at: Date()).isEmpty { submit(review: true) }
                    } label: {
                        Label(topic.rawValue, systemImage: topic.icon)
                            .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color.tile, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).accessibilityIdentifier("quick-" + topic.rawValue)
                }
            }
            if buying { Text("Pick a topic to review the offer. Nothing is shared yet.").font(.footnote).foregroundStyle(.secondary) }
        }
        VStack(spacing: 0) {
            Menu {
                ForEach(DecisionTopic.allCases, id: \.self) { topic in
                    Button(topic.rawValue, systemImage: topic.icon) {
                        if draft.topic != topic { draft.related = nil }
                        draft.topic = topic
                        error = nil
                    }
                }
            } label: { field("Topic", draft.topic?.rawValue ?? "Choose", draft.topic?.icon ?? "square.grid.2x2") }
                .accessibilityIdentifier("selectTopic")
            Divider()
            Menu {
                ForEach(DecisionSource.editable, id: \.self) { source in
                    Button(source.rawValue) { draft.source = source }
                }
            } label: { field("Source", draft.source.rawValue, "arrow.up.forward.app") }
                .accessibilityIdentifier("selectSource")
            Divider()
        }
        if draft.source.attribution != nil {
            Text("You confirm the source when you save. Molterra can’t verify an answer from another app.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if buying { matches }
        if draft.fingerprint == nil && store == nil && !start.fromShop {
            DisclosureGroup("Use a screenshot or file instead") {
                inputs.padding(.top, 10)
            }.font(.subheadline.weight(.medium))
        }
        Text(account.history.persistent
             ? "Keep this step, its source and any link in your private history on this iPhone for 30 days."
             : "History stays on this iPhone until you quit or sign out.").font(.footnote).foregroundStyle(Color.explanation)
        if buying && draft.topic == nil {
            if let store { decline(store) }
        } else if buying {
            let amount = SampleStudy.amount(store?.rewardCents ?? SampleStudy.rewardCents)
            Action("Review \(amount) offer") { submit(review: true) }
                .disabled(draft.topic == nil)
            Text("Simulated credit for an eligible purchase category.").font(.footnote).foregroundStyle(.secondary)
            if let store {
                decline(store)
            } else {
                Button("Save privately instead") { submit(review: false) }
                    .frame(minHeight: 44).disabled(draft.topic == nil)
            }
        } else {
            Action("Save privately") { submit(review: false) }.disabled(draft.topic == nil || draft.step == nil)
            Text("Research alone earns no credit. You can link a purchase later.").font(.footnote).foregroundStyle(.secondary)
        }
        if case .receipt(let file) = start {
            Button("Skip this receipt") { receipts.finish(file); dismiss() }.frame(minHeight: 44)
        }
    }

    private func decline(_ store: ShoppingOffer) -> some View {
        Button("Decline offer", role: .destructive) {
            working = true
            Task {
                defer { working = false }
                do { try await account.decline(store); dismiss() }
                catch { self.error = "Couldn’t confirm. Refresh your inbox." }
            }
        }.frame(minHeight: 44)
    }

    private var quickTopics: [DecisionTopic] {
        var topics: [DecisionTopic] = []
        for point in account.history.entries where point.step == .research && !topics.contains(point.topic) {
            if !account.history.matches(point.topic, at: Date()).isEmpty { topics.append(point.topic) }
            if topics.count == 2 { break }
        }
        for topic in [DecisionTopic.groceries, .food, .shopping, .hotels, .travel, .rides] where !topics.contains(topic) {
            topics.append(topic)
        }
        return Array(topics.prefix(6))
    }

    private func field(_ name: String, _ value: String, _ symbol: String) -> some View {
        HStack {
            Image(systemName: symbol).frame(width: 26).accessibilityHidden(true)
            Text(name).foregroundStyle(Color.explanation)
            Spacer()
            Text(value).fontWeight(.semibold)
            Image(systemName: "chevron.up.chevron.down").font(.caption)
        }.frame(minHeight: 56).contentShape(Rectangle())
    }

    @ViewBuilder private var matches: some View {
        let available = account.history.matches(draft.topic, at: Date())
        if !available.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Did this help you decide?").font(.headline)
                ForEach(available) { point in
                    Button {
                        draft.related = point.id == draft.related ? nil : point.id
                    } label: {
                        HStack(spacing: 12) {
                            DecisionMark(source: point.source, topic: point.topic)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(point.topic.rawValue + " · " + point.source.rawValue).font(.body.weight(.medium))
                                if let attribution = point.source.attribution {
                                    Text(attribution).font(.footnote).foregroundStyle(.secondary)
                                }
                                Text(point.saved.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: draft.related == point.id ? "checkmark.circle.fill" : "circle").font(.title2)
                        }.frame(minHeight: 54).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("linkResearch")
                        .accessibilityAddTraits(draft.related == point.id ? .isSelected : [])
                }
                Text(draft.related == nil ? "Optional. Leave unselected to keep them separate." : "Linked in your private history.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func review(_ quote: ShoppingOffer, _ topic: DecisionTopic) -> some View {
        let amount = SampleStudy.amount(quote.rewardCents)
        Heading("Share this category?")
        Text("Molterra uses your purchase category for shopping research for up to 30 days.")
            .font(.title3).foregroundStyle(Color.explanation)
        VStack(alignment: .leading, spacing: 0) {
            Fact("Purchase category", topic.category.title)
            Fact("Simulated USD credit", amount)
            Fact("Offer expires", quote.expiresAt.formatted(date: .abbreviated, time: .shortened))
        }
        if !account.demo && topic.category == .other && topic != .other {
            Text("Your history will show \(topic.rawValue). Molterra gets only the category Other.")
        }
        Text(account.demo ? "Demo only. Nothing will be sent." :
             "Molterra may analyze this category in Foundry. Your file, source and links stay on this iPhone.")
            .foregroundStyle(Color.explanation)
        if account.history.persistent {
            Text("Sharing also saves your topic, source and any link privately on this iPhone for 30 days.").font(.footnote)
        }
        if submissionUncertain { Text("Check History before starting another offer. You can retry this same decision.") }
        Action(submissionUncertain ? "Retry this decision" : account.demo ? "Try sharing for \(amount)" : "Share for \(amount)") {
            submit(review: false)
        }.accessibilityIdentifier("shareDecision")
        Button("Not now") { dismiss() }.frame(maxWidth: .infinity, minHeight: 44)
    }

    private func submit(review: Bool) {
        guard !working, let topic = draft.topic else { return }
        let session = account.historySession
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try account.history.validate(draft, at: Date())
                if review {
                    if let store { try store.check(at: Date()); offer = store }
                    else { offer = try await account.shoppingOffer() }
                    return
                }
                if let offer {
                    try await account.share(topic.category, offer: offer)
                    // A confirmed ledger transfer survives a failed local write.
                    do { try account.savePoint(draft, offer: offer.id, session: session) }
                    catch { storageFailed = true }
                } else {
                    try account.savePoint(draft, offer: nil, session: session)
                }
                if case .receipt(let file) = start { receipts.finish(file) }
                completed = true
                if store != nil { await account.syncStore() }
            } catch DecisionHistory.Failure.duplicate {
                self.error = "Already saved. Choose another item or check History."
            } catch DecisionHistory.Failure.stale {
                draft.related = nil
                self.error = "That earlier step expired. Review this purchase on its own."
            } catch AccountError.offerClosed {
                self.error = "This offer is closed. Check your inbox for another."
            } catch AccountError.expired {
                self.error = AccountError.expired.localizedDescription
            } catch {
                submissionUncertain = offer != nil
                self.error = submissionUncertain ? "Couldn’t confirm your decision." :
                    review ? "No offer available right now. You can still save privately." : "Couldn’t save this step. Please try again."
            }
        }
    }

    @ViewBuilder private var result: some View {
        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(Color.brandGreen)
        if let offer {
            Heading(SampleStudy.amount(offer.rewardCents) + " credited")
            Text(account.demo ? "Simulated demo credit. No money moved." : "Your simulated credit is in History. It has no cash value.")
        } else { Heading("Saved privately") }
        if storageFailed {
            Text("Your decision went through. We couldn’t save the private entry on this iPhone.")
        } else if let point = account.history.entries.first {
            DecisionTrail(entry: point, entries: account.history.entries)
            if !account.history.persistent { Text("This private history clears when you quit.").font(.footnote) }
        }
        Action("Done") { dismiss() }
    }
}
