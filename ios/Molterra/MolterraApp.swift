import SwiftUI

@main
struct MolterraApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.session != nil { WorkspaceView(model: model) }
                else { SignInView(model: model) }
            }
            .modifier(InsightPresentation(live: model.recordings.live, api: model.api))
            .modifier(AudioImportPresentation(model: model, imports: model.imports))
            .environmentObject(model)
            .font(TypeStyle.reading)
            .tint(Palette.olive)
            .preferredColorScheme(.light)
            .task { await model.restore() }
            .task(id: "\(model.session?.user.id.uuidString ?? "")/\(model.session?.organization.id.uuidString ?? "")/\(scenePhase)") {
                guard scenePhase == .active, model.session != nil else { return }
                // App-level ownership: changing tabs or opening a note must not
                // stop transfers. iOS suspension still requires reopening the app.
                var ticks = 0
                while !Task.isCancelled {
                    await model.syncPending()
                    if ticks % 4 == 0 { await model.reload() }
                    ticks += 1
                    do { try await Task.sleep(for: .seconds(8)) } catch { return }
                }
            }
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var session: Session?
    @Published var marks: [UUID: CompanyMark] = [:]
    private var markRequests: [BrandRequest] = []
    var firstName: String { session?.user.fullName?.split(separator: " ").first.map(String.init) ?? "there" }
    @Published var events: [CalendarEvent] = []
    @Published var meetings: [CallRow] = []
    @Published private(set) var workspaceRevision = 0
    @Published private(set) var processingAllowed = false
    @Published private(set) var deletingAccount = false
    @Published private(set) var deletingRecording = false
    private let consent = ProcessingConsent(defaults: .standard)
    @Published var loading = false
    @Published var error: String?
    let server: URL
    let api: APIClient
    let recordings: RecordingStore
    let sync: SyncEngine
    let imports = AudioImportController()
    private var restored = false
    @Published private(set) var signingOut = false
    @Published private(set) var startingRecording = false

    var changingAccount: Bool { signingOut || deletingAccount }

    var canChangeAccount: Bool {
        !changingAccount && !startingRecording && recordings.activeId == nil
            && !deletingRecording && !sync.running && !imports.busy
    }

    func recording(for id: UUID?) -> LocalRecording? {
        guard let session, let id else { return nil }
        return recordings.items.first { $0.id == id && $0.belongs(to: session, server: server) }
    }

    @discardableResult
    func startRecording(event: CalendarEvent?, for identity: Session) async throws -> Bool {
        guard let session, session.user.id == identity.user.id, session.organization.id == identity.organization.id,
              processingAllowed, !changingAccount, !deletingRecording, !startingRecording else { return false }
        if let activeId = recordings.activeId { return recording(for: activeId) != nil }
        // Reserve the account before the microphone permission prompt suspends the main actor.
        startingRecording = true
        defer { startingRecording = false }
        try await recordings.start(session: session, server: server, event: event, api: api)
        return recording(for: recordings.activeId) != nil
    }

    init() {
        let raw = Bundle.main.object(forInfoDictionaryKey: "MolterraAPIURL") as? String ?? ""
        guard let server = URL(string: raw), server.scheme == "https", server.host != nil,
              server.query == nil, server.fragment == nil, server.user == nil else {
            fatalError("Set MolterraAPIURL to your HTTPS backend in Config/Local.xcconfig before building.")
        }
        self.server = server
        let api = APIClient(baseURL: server)
        self.api = api
        let recordings = RecordingStore()
        self.recordings = recordings
        self.sync = SyncEngine(api: api, store: recordings, server: server)
        #if DEBUG
        if UITestSupport.enabled && UITestSupport.recordingDeletionPreview {
            recordings.installDeletionPreview(session: UITestSupport.session, server: server)
        }
        if UITestSupport.enabled && UITestSupport.syncPreview {
            recordings.installSyncPreview(session: UITestSupport.session, server: server)
        }
        if UITestSupport.enabled && UITestSupport.recordingPreview {
            recordings.installPreview(session: UITestSupport.recordingOwner, server: server)
        }
        #endif
    }

    func restore() async {
        guard !restored else { return }
        restored = true
        do { installSession(try await api.restore()); await reload() }
        catch { self.error = error.localizedDescription }
        #if DEBUG
        if UITestSupport.enabled && UITestSupport.importPreview {
            do {
                let source = try UITestSupport.importFixture()
                openAudioImport()
                await prepareAudioImport(source)
                try? FileManager.default.removeItem(at: source)
            } catch { imports.error = error.localizedDescription }
        }
        #endif
    }

    func reload() async {
        guard let identity = session, !loading, !changingAccount, !deletingRecording else { return }
        let revision = workspaceRevision
        loading = true
        defer { loading = false }
        do {
            struct Events: Decodable { let events: [CalendarEvent] }
            let result: Events = try await api.get("/api/calendar/events")
            // The notes ledger excludes deleted meetings. The legacy /meetings
            // inventory can still contain them and must not repopulate Today.
            let recent: CallPage = try await api.get("/api/notes/calls")
            guard session?.user.id == identity.user.id, session?.organization.id == identity.organization.id,
                  revision == workspaceRevision, !changingAccount, !deletingRecording else { return }
            events = result.events.filter { $0.status != "cancelled" && ($0.endTime ?? $0.startTime ?? .distantPast) > Date() }
                .sorted { ($0.startTime ?? .distantFuture) < ($1.startTime ?? .distantFuture) }
            meetings = recent.rows
            workspaceRevision += 1
            error = nil
            await resolveMarks(identity: identity)
        } catch {
            guard session?.user.id == identity.user.id, session?.organization.id == identity.organization.id, !changingAccount else { return }
            self.error = "Couldn't refresh your workspace. You can still record. \(error.localizedDescription)"
        }
    }

    private func resolveMarks(identity: Session) async {
        let local = recordings.items.filter { $0.belongs(to: identity, server: server) }.prefix(5)
        let items = events.prefix(8).map { BrandRequest(key: $0.id.uuidString, title: $0.displayTitle, attendees: $0.attendees?.compactMap(\.email) ?? []) }
            + meetings.prefix(8).map { BrandRequest(key: $0.id.uuidString, title: $0.headline) }
            + local.map { BrandRequest(key: $0.id.uuidString, title: $0.title) }
        let retained = BrandBatch(requests: items).retaining(Dictionary(uniqueKeysWithValues: marks.map { ($0.key.uuidString, $0.value) }), from: markRequests)
        marks = retained.reduce(into: [:]) { if let id = UUID(uuidString: $1.key) { $0[id] = $1.value } }
        markRequests = items
        do {
            let result = try await api.resolveBrands(items)
            guard session?.user.id == identity.user.id, session?.organization.id == identity.organization.id else { return }
            for (key, mark) in result { if let id = UUID(uuidString: key) { marks[id] = mark } }
        } catch { /* Identity fallbacks remain available offline. */ }
    }

    func syncPending(retry: UUID? = nil) async {
        guard let session, processingAllowed, !changingAccount else { return }
        if await sync.sync(session: session, retry: retry) { await reload() }
    }

    func openAudioImport() {
        guard recordings.activeId == nil, !startingRecording, !changingAccount, !deletingRecording else {
            error = "Finish the current recording or deletion before importing audio."
            return
        }
        imports.presented = true
    }

    func prepareAudioImport(_ url: URL) async {
        guard recordings.activeId == nil, !startingRecording, !changingAccount, !deletingRecording else { return }
        await imports.prepare(url)
    }

    func confirmAudioImport(title: String, recordedAt: Date, permission: Bool) {
        guard permission, processingAllowed, !imports.busy, !changingAccount, !deletingRecording, !startingRecording,
              recordings.activeId == nil, let session, let draft = imports.draft else { return }
        do {
            try recordings.importAudio(draft, session: session, server: server, title: title, recordedAt: recordedAt)
            imports.committed()
            Task { await syncPending() }
        } catch { imports.error = error.localizedDescription }
    }

    private var recordingDeletion: RecordingDeletion {
        RecordingDeletion(api: api, store: recordings, sync: sync, server: server)
    }

    func removeLocalRecording(_ id: UUID) async throws {
        guard let session, !changingAccount, !deletingRecording, !startingRecording else { throw MobileError.message("Wait for the current recording or account change to finish.") }
        guard recordings.activeId != id else { throw MobileError.message("Finish this recording before removing it.") }
        deletingRecording = true
        defer { deletingRecording = false }
        try await recordingDeletion.removeLocal(id, session: session)
    }

    func deleteMeeting(_ id: UUID) async throws {
        guard let session, !changingAccount, !deletingRecording, !startingRecording else { throw MobileError.message("Wait for the current recording or account change to finish.") }
        guard !recordings.items.contains(where: { $0.meetingId == id && $0.id == recordings.activeId }) else {
            throw MobileError.message("Finish this recording before deleting its meeting.")
        }
        deletingRecording = true
        defer { deletingRecording = false }
        let warning = try await recordingDeletion.deleteMeeting(id, session: session)
        meetings.removeAll { $0.id == id }
        marks[id] = nil
        workspaceRevision += 1
        error = warning
    }

    private func installSession(_ restored: Session?) {
        session = restored
        if let activeId = recordings.activeId, recording(for: activeId) == nil { recordings.stop() }
        if session != nil { CompanyLogoImages.shared.prepareForSession() }
        #if DEBUG
        if UITestSupport.enabled { processingAllowed = session != nil && !UITestSupport.privacyPreview; return }
        #endif
        processingAllowed = session.map { consent.allows($0, server: server) } ?? false
    }

    func setProcessingConsent(_ allowed: Bool) {
        guard let session, canChangeAccount else { return }
        consent.set(allowed, for: session, server: server)
        processingAllowed = allowed
    }

    func deleteAccount(confirmEmail: String) async -> Bool {
        guard let identity = session, canChangeAccount else {
            error = "Finish your recording and wait for the current upload before deleting your account."
            return false
        }
        guard confirmEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == identity.user.email.lowercased() else {
            error = "Enter your account email to confirm deletion."
            return false
        }
        deletingAccount = true; error = nil
        defer { deletingAccount = false }
        do {
            _ = try await api.request("/api/profile/account", method: "DELETE", json: ["confirm_email": confirmEmail])
        } catch { self.error = error.localizedDescription; return false }

        // A rejected server deletion must never erase the user's local copy.
        // Successful deletion spans this user's workspaces on this backend.
        endCapture()
        var cleanupFailed = !imports.discardAfterAccountDeletion()
        for item in recordings.items where item.userId == identity.user.id && item.server == server.absoluteString {
            do { try recordings.delete(item) } catch { cleanupFailed = true }
        }
        do { if try recordings.hasUnattributedFiles() { cleanupFailed = true } }
        catch { cleanupFailed = true }
        consent.removeAccount(userID: identity.user.id, server: server)
        await CompanyLogoImages.shared.removeAll()
        do { try await api.forgetSession() } catch { cleanupFailed = true }
        clearWorkspace()
        error = cleanupFailed
            ? "Your account was deleted. Some local files or sign-in details could not be removed. Remove Molterra from this iPhone to clear its local recordings."
            : "Your account has been deleted."
        return true
    }

    func signOut() async {
        guard session != nil, canChangeAccount else { error = "Save your recording and wait for the current import, upload or deletion to finish before signing out."; return }
        signingOut = true
        defer { signingOut = false }
        guard imports.discard() else { error = imports.error; return }
        do {
            try await api.signOut()
            endCapture()
            await CompanyLogoImages.shared.removeAll()
            clearWorkspace()
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func endCapture() {
        if recordings.activeId != nil { recordings.stop() }
        else { recordings.live.stop() }
    }

    private func clearWorkspace() {
        session = nil
        events = []
        meetings = []
        marks = [:]
        markRequests = []
        recordings.error = nil
        processingAllowed = false
        workspaceRevision += 1
    }

    func signIn(_ data: Data) async throws {
        guard session == nil, !changingAccount else { throw CancellationError() }
        installSession(try await api.accept(data))
        await reload()
    }
}

struct PrimaryButton: View {
    let title: String
    var icon = "arrow.right"
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            ActionLabel(title: title, icon: icon)
                .background(Palette.teal, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
        }.buttonStyle(TactileButtonStyle())
    }
}

struct SignInView: View {
    @ObservedObject var model: AppModel
    private var passwordResetURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "MolterraWebsiteURL") as? String,
              var url = URLComponents(string: raw), url.scheme == "https",
              url.host != nil, url.user == nil, url.password == nil else { return nil }
        url.path = "/"
        url.query = nil
        url.fragment = "/auth?mode=forgot"
        return url.url
    }
    @State private var email = ""
    @State private var code = ""
    @State private var password = ""
    @State private var usePassword = false
    @State private var codeSent = false
    @State private var mfaToken: String?
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                MolterraWordmark().padding(.top, 20)
                PageHeading(
                    title: codeSent ? (mfaToken == nil ? "Check your inbox." : "Verify your identity.") : "Welcome back.",
                    subtitle: codeSent
                        ? (mfaToken == nil ? "Enter the code sent to \(email)." : "Enter your authenticator or recovery code.")
                        : "Sign in to your Molterra workspace."
                ).padding(.top, 24)
                VStack(alignment: .leading, spacing: 12) {
                    Text(codeSent ? "Sign-in code" : "Work email").font(TypeStyle.row)
                    if !codeSent {
                        TextField("", text: $email, prompt: Text(verbatim: "you@company.com").foregroundStyle(Palette.soft))
                            .textContentType(.emailAddress).keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .font(TypeStyle.reading).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityLabel("Work email")
                        if usePassword {
                            Text("Password").font(TypeStyle.row).padding(.top, 8)
                            SecureField("Password", text: $password).textContentType(.password)
                                .font(TypeStyle.reading).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 14))
                            if let passwordResetURL {
                                Link("Forgot password?", destination: passwordResetURL)
                                    .font(TypeStyle.body).frame(minHeight: 44)
                            }
                        }
                    } else {
                        TextField("", text: $code, prompt: Text("Enter your code").foregroundStyle(Palette.soft))
                            .textContentType(.oneTimeCode).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(mfaToken == nil ? .numberPad : .asciiCapable)
                            .font(TypeStyle.reading.monospacedDigit()).padding(18).background(.white, in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityLabel("Sign-in code")
                    }
                    if !codeSent && !usePassword { Text("We’ll email you a sign-in code.").font(TypeStyle.metadata).foregroundStyle(Palette.soft) }
                }
                VStack(alignment: .leading, spacing: 16) {
                    PrimaryButton(title: busy ? "Please wait…" : codeSent || usePassword ? "Sign in" : "Continue with email") { Task { await submit() } }.disabled(busy)
                    if codeSent {
                        Button("Use a different email") { codeSent = false; code = ""; password = ""; mfaToken = nil; message = nil }
                            .font(TypeStyle.body).frame(minHeight: 44).disabled(busy)
                    } else {
                        Button(usePassword ? "Use an email code instead" : "Sign in with password") {
                            usePassword.toggle(); password = ""; message = nil
                        }.font(TypeStyle.body).frame(minHeight: 44).disabled(busy)
                    }
                    if let message = message ?? model.error {
                        Text(message).font(TypeStyle.metadata).foregroundStyle(Palette.coral).lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.updatesFrequently)
                    }
                }
                Text("An existing Molterra account is required.").font(TypeStyle.metadata).foregroundStyle(Palette.soft)
                LegalLinks()
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.scrollDismissesKeyboard(.interactively).background(Palette.paper).foregroundStyle(Palette.ink)
    }

    private func submit() async {
        busy = true; message = nil
        defer { busy = false }
        do {
            if !codeSent && !usePassword {
                email = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let data = try await model.api.request("/auth/code/request", method: "POST", json: ["email": email, "purpose": "login"], authenticated: false)
                struct Response: Decodable { let ok: Bool }
                guard try Wire.decoder().decode(Response.self, from: data).ok else { throw MobileError.message("Use the email linked to your Molterra workspace.") }
                codeSent = true
            } else {
                email = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let path = mfaToken != nil ? "/auth/mfa/verify" : usePassword ? "/auth/login" : "/auth/code/verify"
                let body = mfaToken.map { ["mfa_token": $0, "code": code] }
                    ?? (usePassword ? ["email": email, "password": password] : ["email": email, "code": code])
                let data = try await model.api.request(path, method: "POST", json: body, authenticated: false)
                struct Challenge: Decodable { let mfaToken: String?; let codeError: String? }
                let challenge = try Wire.decoder().decode(Challenge.self, from: data)
                if let reason = challenge.codeError {
                    throw MobileError.message(reason == "expired" ? "This code has expired. Tap “Use a different email” and enter your email address again to request a new code." : "That code doesn’t match. Check your latest sign-in email and try again.")
                }
                if let token = challenge.mfaToken {
                    mfaToken = token; code = ""; password = ""; codeSent = true
                } else {
                    password = ""
                    try await model.signIn(data)
                }
            }
        } catch { message = error.localizedDescription }
    }
}
