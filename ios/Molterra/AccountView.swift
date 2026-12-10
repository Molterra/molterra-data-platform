import AppIntents
import SwiftUI

enum ProductLinks {
    static let privacy = URL(string: "https://molterra.com/#/website/privacy")!
    static let terms = URL(string: "https://molterra.com/#/website/terms")!
    static let support = URL(string: "https://molterra.com/#/website/support")!
    static let processors = URL(string: "https://molterra.com/#/website/trust#service-providers")!
}

struct LegalLinks: View {
    var body: some View {
        HStack(spacing: 20) {
            Link("Privacy policy", destination: ProductLinks.privacy)
            Link("Terms", destination: ProductLinks.terms)
            Link("Support", destination: ProductLinks.support)
        }.font(TypeStyle.metadata).foregroundStyle(Palette.olive).frame(minHeight: 44)
    }
}

struct ProcessingConsentView: View {
    @ObservedObject var model: AppModel
    var importing = false
    var close: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MolterraWordmark()
                PageHeading(title: importing ? "Before you import" : "Before you record", subtitle: "Your conversation becomes part of your workspace.")
                VStack(alignment: .leading, spacing: 16) {
                    Text(importing ? "Make sure you have permission to upload and process this recording." : "Make sure everyone knows you’re recording and that you have their permission.").font(TypeStyle.row)
                    Text("Molterra uses third-party AI services to turn conversations into transcripts, notes and useful context. These services receive your audio, transcript and relevant workspace information to process your recording and provide live assistance.").font(TypeStyle.reading).lineSpacing(4)
                    Text("Results are saved in your Molterra workspace. You can withdraw permission in Account to pause new recordings and uploads from this iPhone. Work already sent may finish, and information already saved in your workspace remains available.").font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4)
                    Link("How your information is used", destination: ProductLinks.privacy).font(TypeStyle.row)
                    Link("Our service providers", destination: ProductLinks.processors).font(TypeStyle.body)
                }.surface()
                PrimaryButton(title: "Allow AI processing", icon: "checkmark") {
                    model.setProcessingConsent(true)
                    if model.processingAllowed { close() }
                }.disabled(!model.canChangeAccount)
                Button("Not now", action: close).font(TypeStyle.row).frame(maxWidth: .infinity, minHeight: 44)
            }.padding(24)
        }.background(Palette.paper).foregroundStyle(Palette.ink).presentationDragIndicator(.visible)
    }
}

struct AccountView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var recordings: RecordingStore
    @ObservedObject var sync: SyncEngine
    @Environment(\.dismiss) private var dismiss
    @State private var showConsent = false
    private var busy: Bool { !model.canChangeAccount }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        IdentityMark(name: model.session?.user.fullName ?? "You", person: true, size: 52)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(model.session?.user.fullName ?? "Your account").font(TypeStyle.section)
                            Text(model.session?.user.email ?? "").font(TypeStyle.metadata).foregroundStyle(Palette.soft)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(model.session?.organization.name ?? "Your workspace").font(TypeStyle.row)
                        Text("Recordings sync to this workspace. Pending audio stays on this iPhone after you sign out and can only sync with the same account.").font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4)
                    }.surface()
                    VStack(alignment: .leading, spacing: 12) {
                        Label("AI processing", systemImage: "waveform").font(TypeStyle.section)
                        Text(model.processingAllowed ? "Allowed for this account and workspace on this iPhone. Molterra uses third-party AI services for transcripts, notes, memory and live assistance." : "New recordings and uploads from this iPhone are paused. Work already sent may finish, and saved workspace notes remain available.")
                            .font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4)
                        Link("How your information is used", destination: ProductLinks.privacy).font(TypeStyle.body)
                        if model.processingAllowed {
                            Button("Pause AI processing") { model.setProcessingConsent(false) }.font(TypeStyle.row).disabled(busy)
                        } else {
                            Button("Review AI processing") { showConsent = true }.font(TypeStyle.row).disabled(busy)
                        }
                        if busy { Text("Finish recording and wait for the current upload before changing account settings.").font(TypeStyle.metadata).foregroundStyle(Palette.soft) }
                    }.surface()
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Purchase reminder", systemImage: "bell").font(TypeStyle.section)
                        if #available(iOS 27, *),
                           let url = ReminderTemplate.url(from: Bundle.main.object(forInfoDictionaryKey: "MolterraReminderTemplateURL") as? String) {
                            Text("Review the optional automation in Shortcuts.")
                                .font(TypeStyle.body).foregroundStyle(Palette.soft)
                            Link("Add purchase reminder", destination: url).font(TypeStyle.row)
                                .accessibilityIdentifier("add-purchase-reminder")
                        } else {
                            Text("Say “Show my Molterra reminder” to Siri, or run it in Shortcuts.")
                                .font(TypeStyle.body).foregroundStyle(Palette.soft)
                            ShortcutsLink().accessibilityIdentifier("built-in-reminder-shortcuts")
                        }
                    }.surface()
                    LegalLinks()
                    Hairline()
                    Button(model.signingOut ? "Signing out…" : "Sign out") { Task { await model.signOut(); if model.session == nil { dismiss() } } }
                        .font(TypeStyle.row).disabled(busy).frame(minHeight: 44)
                    NavigationLink("Delete account") { DeleteAccountView(model: model) }
                        .font(TypeStyle.row).foregroundStyle(Palette.coral).disabled(busy).frame(minHeight: 44)
                    if let error = model.error { Text(error).font(TypeStyle.metadata).foregroundStyle(Palette.coral) }
                }.padding(24)
            }.background(Palette.paper).foregroundStyle(Palette.ink).navigationTitle("Account").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(model.changingAccount) } }
                .sheet(isPresented: $showConsent) { ProcessingConsentView(model: model) { showConsent = false } }
        }.presentationDragIndicator(.visible).interactiveDismissDisabled(model.changingAccount)
    }
}

struct DeleteAccountView: View {
    @ObservedObject var model: AppModel
    @State private var email = ""
    @State private var confirm = false
    private var matches: Bool {
        guard let expected = model.session?.user.email else { return false }
        return email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == expected.lowercased()
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeading(title: "Delete your account", subtitle: "This permanently removes your Molterra account.")
                Text("Workspaces where you are the only member, including their meetings, notes and memory, will be deleted and their subscriptions canceled. In a shared workspace, transfer ownership and any meetings or notes you own before deleting your account.")
                    .font(TypeStyle.reading).lineSpacing(4)
                Text("After the server confirms deletion, recordings for this account are removed from this iPhone. This cannot be undone.").font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Enter your account email to confirm.").font(TypeStyle.row)
                    TextField("Account email", text: $email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .font(TypeStyle.reading).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 14))
                        .disabled(model.changingAccount)
                }
                if let error = model.error { Text(error).font(TypeStyle.metadata).foregroundStyle(Palette.coral) }
                Button(role: .destructive) { confirm = true } label: {
                    ActionLabel(title: model.deletingAccount ? "Deleting account…" : "Delete my account", icon: "trash")
                        .background(Palette.coral, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
                }.disabled(!matches || !model.canChangeAccount).accessibilityIdentifier("delete-account-submit")
                LegalLinks()
            }.padding(24)
        }.scrollDismissesKeyboard(.interactively).background(Palette.paper).foregroundStyle(Palette.ink)
            .navigationTitle("Delete account").navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(model.changingAccount)
            .alert("Permanently delete your account?", isPresented: $confirm) {
                Button("Delete permanently", role: .destructive) { Task { _ = await model.deleteAccount(confirmEmail: email) } }
                Button("Keep account", role: .cancel) { }
            } message: { Text("Your account, its sole-member workspaces and local recordings will be removed. This cannot be undone.") }
    }
}
