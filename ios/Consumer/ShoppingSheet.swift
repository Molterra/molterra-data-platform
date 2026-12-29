import PhotosUI
import SwiftUI

struct ShoppingSheet: View {
    let area: Onboarding.LifeArea
    @Binding var answers: Onboarding
    var generalChat = false
    var file: LocalReceipt?
    var checkout: ShoppingOffer?
    @EnvironmentObject private var receipts: ReceiptSync
    var afterAI = false
    @EnvironmentObject private var reminders: AssistantReminders
    private var isReview: Bool { file != nil || checkout != nil || afterAI }
    private var intro: Bool { !generalChat && !isReview && chat.turns.isEmpty && offer == nil }
    @EnvironmentObject private var account: ParticipantAccount
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var chat = ShoppingChat()
    @State private var draft = ""
    @State private var photo: PhotosPickerItem?
    @State private var scanning = false
    @State private var category: PurchaseCategory?
    @State private var offer: ShoppingOffer?
    @State private var working = false
    @State private var problem: String?
    @State private var shared = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if offer != nil && !shared {
                    Button { offer = nil; problem = nil } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }.accessibilityLabel("Edit answer")
                }
                if !intro {
                    Text(offer != nil || isReview ? "Purchase study" : generalChat ? "Shopping chat" : area.shortTitle)
                        .font(.headline).accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                        .frame(width: 32, height: 32).background(Color.tile, in: Circle())
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Done")
            }.padding(.horizontal, 22).padding(.top, 12)
            if !intro { Divider() }
            if let offer, let category {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if shared { receipt(category, offer: offer) } else { review(category, offer: offer) }
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if isReview {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if afterAI {
                            Heading("Did AI help you shop?")
                            Text("Choose a category only if you bought something. Sharing an eligible category earns $0.25 in simulated credit.")
                                .font(.title3).foregroundStyle(Color.explanation)
                        } else {
                            Heading("What did you buy?")
                            Text(file?.name ?? "Your paired store sent a checkout. Choose one category to review.")
                                .foregroundStyle(Color.explanation)
                        }
                        categories
                        if afterAI {
                            Divider()
                            Text("Your question count stays on this iPhone until you quit or sign out. Molterra never gets your prompt or the assistant’s response.")
                                .font(.subheadline).foregroundStyle(Color.explanation)
                            Button("Count my question only") {
                                reminders.session.confirm()
                                dismiss()
                            }.font(.headline).frame(minHeight: 44)
                            Text("No category shared or credit earned.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if let checkout {
                            Button("Decline offer", role: .destructive) {
                                working = true
                                Task {
                                    defer { working = false }
                                    do { try await account.decline(checkout); dismiss() }
                                    catch { problem = "Couldn’t confirm the decision. Refresh your inbox." }
                                }
                            }.frame(minHeight: 44)
                        } else if let file {
                            Button("Skip this receipt") { receipts.finish(file); dismiss() }.frame(minHeight: 44)
                        }
                        feedback
                    }.padding(24)
                }
            } else {
                conversation
                composer
            }
        }
        .presentationBackground(Color(uiColor: .systemBackground))
        .presentationContentInteraction(.scrolls)
        .presentationDetents(intro && !size.isAccessibilitySize && receipts.folder == nil && !typing
            ? [.height(640), .large] : [.large])
        .tint(.primary)
        .disabled(working)
        .interactiveDismissDisabled(working)
        .task {
            if let file, file.choices.count == 1 { category = file.choices[0] }
            guard generalChat else { return }
            await Task.yield()
            typing = true
        }
        .task(id: photo) {
            guard let photo else { return }
            scanning = true
            problem = nil
            defer { scanning = false; self.photo = nil }
            do {
                guard let bytes = try await photo.loadTransferable(type: Data.self) else { throw AccountError.invalid }
                let text = try await Task.detached(priority: .userInitiated) { try ReceiptFolder.readPicture(bytes) }.value
                try Task.checkCancellation()
                respond(text, scan: true)
            } catch {
                problem = "I couldn’t read that picture. Try a clearer one or tell me what you bought."
            }
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if intro {
                        Heading(area.shortTitle)
                        Text(area.prompt).font(.title3).tracking(-0.35).lineSpacing(3)
                            .foregroundStyle(Color.explanation).fixedSize(horizontal: false, vertical: true)
                    } else {
                        response(generalChat ? "Where do you shop, and what do you usually buy there?" : area.prompt)
                    }
                    if chat.turns.isEmpty { starters }
                    ForEach(chat.turns) { turn in
                        Text(turn.message)
                            .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 12)
                            .background(Color.brandGreen, in: RoundedRectangle(cornerRadius: 20))
                            .padding(.leading, 34).frame(maxWidth: .infinity, alignment: .trailing)
                        response(turn.reply).id(turn.id)
                    }
                    if !chat.turns.isEmpty { categories }
                    if scanning { ProgressView("Reading on your iPhone…") }
                    feedback
                    if working { ProgressView("Getting your offer…") }
                }
                .padding(.horizontal, 24).padding(.top, intro ? 0 : 22).padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.turns.count) {
                if let last = chat.turns.last { proxy.scrollTo(last.id, anchor: .top) }
            }
            .onChange(of: problem) {
                if problem != nil { proxy.scrollTo("feedback", anchor: .bottom) }
            }
        }
    }

    private func response(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image("MolterraMark").resizable().frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
            Text(message).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    @ViewBuilder private var starters: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) :
                                                AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 16) {
            Text("Tap a logo to start a message").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            layout {
                ForEach(area.examples) { example in
                    Button {
                        draft = example.starter
                        typing = true
                    } label: {
                        let stack = size.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
                        stack {
                            BrandMark(brand: example.brand, size: 48)
                            Text(example.name).font(.subheadline.weight(.medium)).tracking(-0.3)
                        }.frame(maxWidth: .infinity, alignment: size.isAccessibilitySize ? .leading : .center)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Draft a message about this purchase")
                }
            }
        }.padding(.vertical, 6)
        if !generalChat {
            VStack(alignment: .leading, spacing: 9) {
                if area == .merchants { StoreConnection() }
                ReceiptConnection(primary: true)
                if receipts.folder == nil {
                    Text("This iPhone checks your receipt folder when you return, until you quit or sign out.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    ReceiptInbox(answers: $answers)
                }
            }
        }
        VStack(spacing: 0) {
            PhotosPicker(selection: $photo, matching: .images) {
                HStack(spacing: 12) {
                    Image(systemName: "text.viewfinder").font(.title3).frame(width: 24)
                    Text("Scan a receipt or screenshot").font(.body.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.secondary)
                }.frame(minHeight: 52).multilineTextAlignment(.leading).contentShape(Rectangle())
            }.disabled(scanning).accessibilityIdentifier("scanReceipt")
            if !generalChat {
                Divider()
                sourceShortcut
            }
        }
        Label("Chat stays on this iPhone", systemImage: "lock.fill")
            .font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder private var sourceShortcut: some View {
        if answers.areas[area] == nil {
            Button {
                answers.turnOn(area, at: Date())
                // Keep an unfinished message or a scan in progress on screen.
                if draft.isEmpty && photo == nil && !scanning { dismiss() }
            } label: {
                Label("Add shortcut", systemImage: "plus").fontWeight(.medium).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            }
        } else {
            Label("Shortcut added", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            PhotosPicker(selection: $photo, matching: .images) {
                Image(systemName: "photo").font(.system(size: 21)).frame(width: 44, height: 46)
                    .background(Color.tile, in: Circle())
            }.accessibilityLabel("Scan a receipt or screenshot").accessibilityIdentifier("scan")
            HStack(alignment: .bottom, spacing: 6) {
                TextField("Message Molterra", text: $draft, axis: .vertical).lineLimit(1...4)
                    .focused($typing).padding(.leading, 14).padding(.vertical, 12)
                    .onChange(of: draft) { if draft.count > 500 { draft = String(draft.prefix(500)) } }
                let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button { respond(draft) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(empty ? Color.secondary : Color.brandGreen, in: Circle())
                        .padding(6).contentShape(Rectangle())
                }.accessibilityLabel("Send message").disabled(empty)
            }
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 23))
        }.disabled(scanning).padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func respond(_ message: String, scan: Bool = false) {
        typing = false
        problem = nil
        chat.respond(to: message, scan: scan)
        category = chat.suggestions.count == 1 ? chat.suggestions.first : nil
        if !scan { draft = "" }
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: size.isAccessibilitySize ? 1 : 2)) {
                ForEach(PurchaseCategory.allCases, id: \.self) { choice in
                    Button {
                        category = choice
                        problem = nil
                        typing = false
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: choice == category ? "checkmark.circle.fill" : "circle")
                            Text(choice.title).font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(choice == category ? Color.white : .primary)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(choice == category ? Color.brandGreen : Color.tile, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).accessibilityLabel(choice.title)
                        .accessibilityAddTraits(choice == category ? .isSelected : [])
                }
            }
            Action("Review category") { requestOffer() }.disabled(category == nil || scanning || working)
            Text(account.demo ? "This is an offline demo. Nothing will be sent." :
                    checkout == nil ? "Your files and messages stay on this iPhone." : "You’ll review the terms before sharing.")
                .font(.footnote).foregroundStyle(Color.explanation)
        }
    }

    private func requestOffer() {
        guard !working, category != nil else { return }
        typing = false
        if let checkout {
            guard checkout.expiresAt > Date() else { problem = "This offer has expired."; return }
            offer = checkout
            return
        }
        working = true
        problem = nil
        Task { @MainActor in
            defer { working = false }
            do { offer = try await account.shoppingOffer() }
            catch AccountError.expired { problem = AccountError.expired.localizedDescription }
            catch AccountError.offerClosed { problem = "No more offers today. Try again tomorrow." }
            catch AccountError.invalid { problem = "This offer doesn’t match the study terms. No category was sent." }
            catch { problem = "Couldn’t get an offer. Try again later. No category was sent." }
        }
    }

    @ViewBuilder private var feedback: some View {
        if let problem {
            Label(problem, systemImage: "exclamationmark.circle")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary).id("feedback")
        }
    }

    @ViewBuilder private func review(_ choice: PurchaseCategory, offer: ShoppingOffer) -> some View {
        Heading("Share \(choice.title)?")
        Text("Molterra would keep your purchase category, **\(choice.title)**, for up to **\(offer.terms.retentionDays) days** to study shopping habits.")
            .font(.title3).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        Text(account.demo ? "This is a demo. Nothing leaves your iPhone." :
             "Sharing saves the category to your account now and lets Molterra analyze it in Foundry. Your words, files and store name stay private.")
            .foregroundStyle(Color.explanation)
        if afterAI {
            Text("This also adds one to the question count on this iPhone for this session.").font(.footnote)
        }
        Divider()
        Label(SampleStudy.amount(offer.rewardCents) + " simulated USD credit", systemImage: "creditcard")
        Label("Expires " + offer.expiresAt.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
        feedback
        if working { ProgressView("Saving…") }
        Action(account.demo ? "Try sharing \(choice.title)" : "Share \(choice.title) now") {
            guard !working else { return }
            working = true
            problem = nil
            Task { @MainActor in
                defer { working = false }
                do {
                    try await account.share(choice, offer: offer)
                    shared = true
                    if afterAI { reminders.session.confirm() }
                    if let file { receipts.finish(file) }
                    if checkout != nil { await account.syncStore() }
                    chat = ShoppingChat()
                    draft = ""
                } catch AccountError.offerClosed {
                    self.offer = nil
                    problem = AccountError.offerClosed.localizedDescription
                } catch AccountError.expired {
                    problem = AccountError.expired.localizedDescription
                } catch {
                    problem = "Couldn’t confirm the save. Retry this offer to check it without a second credit."
                }
            }
        }
        Action("Not now", secondary: true) { dismiss() }
    }

    @ViewBuilder private func receipt(_ choice: PurchaseCategory, offer: ShoppingOffer) -> some View {
        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(Color.brandGreen)
        Heading(account.demo ? "Demo complete" : "Category saved")
        Text(account.demo ? "You chose \(choice.title). Nothing left this iPhone." :
                "You shared \(choice.title) with Molterra for up to 30 days. You can delete your account and shared categories in Privacy.")
        if !account.demo {
            Fact("Credit in History", SampleStudy.amount(offer.rewardCents) + " simulated USD")
        }
        Action("Close") { dismiss() }
    }
}
