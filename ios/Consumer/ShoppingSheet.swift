import PhotosUI
import SwiftUI
import Vision

struct ShoppingSheet: View {
    let area: Onboarding.LifeArea
    @Binding var answers: Onboarding
    var generalChat = false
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
                Text(offer == nil ? (generalChat ? "Shopping chat" : area.shortTitle) : "Purchase study")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }.frame(minHeight: 44).fontWeight(.semibold)
            }.padding(.horizontal, 22).padding(.top, 12)
            Divider()
            if let offer, let category {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if shared { receipt(category, offer: offer) } else { review(category, offer: offer) }
                    }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                conversation
                composer
            }
        }
        .tint(.primary)
        .disabled(working)
        .interactiveDismissDisabled(working)
        .task {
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
                let text = try await Self.readPicture(bytes)
                try Task.checkCancellation()
                respond(text, scan: true)
            } catch {
                problem = "I couldn’t read that picture. Try a clearer one or tell me what you bought."
            }
        }
    }

    /// The picker grants one image. Only the resulting enum can reach the offer API.
    private nonisolated static func readPicture(_ data: Data) async throws -> String {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2300
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw AccountError.invalid
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Label("Chat stays on this iPhone", systemImage: "lock.fill")
                        .font(.footnote.weight(.medium)).foregroundStyle(Color.explanation)
                    response(area.prompt)
                    if chat.turns.isEmpty {
                        starters
                    }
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
                .padding(22).frame(maxWidth: .infinity, alignment: .leading)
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
        VStack(alignment: .leading, spacing: 10) {
            Text("Start with an example").font(.subheadline).foregroundStyle(Color.explanation)
            layout {
                ForEach(area.examples) { example in
                    Button {
                        draft = example.starter
                        typing = true
                    } label: {
                        VStack(spacing: 8) {
                            BrandMark(brand: example.brand, size: 40)
                            Text(example.name).font(.footnote.weight(.medium))
                        }
                        .padding(.vertical, 14).frame(maxWidth: .infinity)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 15))
                    }.buttonStyle(.plain).accessibilityHint("Fill in a message you can edit")
                }
            }
            Text("Tap a logo to draft a message. You won’t sign in or give Molterra access to that account.")
                .font(.footnote).foregroundStyle(Color.explanation)
        }
        PhotosPicker(selection: $photo, matching: .images) {
            HStack(spacing: 12) {
                Image(systemName: "text.viewfinder").font(.title2)
                Text("Scan a receipt or screenshot").font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.secondary)
            }.frame(minHeight: 48).multilineTextAlignment(.leading).contentShape(Rectangle())
        }.disabled(scanning).accessibilityIdentifier("scanReceipt")
        if !generalChat {
            Divider()
            sourceShortcut
        }
    }

    @ViewBuilder private var sourceShortcut: some View {
        if answers.areas[area] == nil {
            Button { answers.turnOn(area, at: Date()) } label: {
                Label("Add to my sources", systemImage: "plus.circle").fontWeight(.semibold).frame(minHeight: 44)
            }
        } else {
            Label("Added to my sources", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.medium))
            if area == .assistants {
                DisclosureGroup("Assistants I use on this phone") {
                    ForEach(Onboarding.Assistant.allCases, id: \.self) { assistant in
                        AssistantChip(assistant: assistant, assistants: Binding(
                            get: { answers.assistants },
                            set: { if $0 != answers.assistants { answers.toggle(assistant) } }
                        ))
                    }
                }
            }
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
                    "Review requests an offer. Your words and pictures stay on this phone.")
                .font(.footnote).foregroundStyle(Color.explanation)
        }
    }

    private func requestOffer() {
        guard !working, category != nil else { return }
        typing = false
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
        Text(account.demo ? "Try a simulated approval. Nothing leaves your phone." :
                "This saves one category to your account now, even if you skip saving setup. You also allow Molterra to analyze this category in Foundry.")
        VStack(spacing: 0) {
            Fact("Field", "Purchase category · " + choice.title)
            Fact("Recipient", offer.terms.recipient)
            Fact("Purpose", offer.terms.purpose)
            Fact("Retention", "Up to \(offer.terms.retentionDays) days")
            Fact("Offer expires", offer.expiresAt.formatted(date: .abbreviated, time: .shortened))
            Fact("Reward", SampleStudy.amount(offer.rewardCents) + " simulated USD")
        }
        Text("Your message, picture, store name and amount stay private.").font(.footnote).foregroundStyle(Color.explanation)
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
