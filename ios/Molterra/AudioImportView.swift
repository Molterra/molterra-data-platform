import AVKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AudioImportController: ObservableObject {
    @Published private(set) var draft: AudioImportDraft?
    @Published private(set) var busy = false
    @Published var presented = false
    @Published var error: String?
    static var draftDirectory: URL { storage("ImportDrafts") }
    static var recordingsDirectory: URL { storage("Recordings") }
    private static func storage(_ name: String) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if DEBUG
        let directory = UITestSupport.enabled ? "UITest" + name : name
        #else
        let directory = name
        #endif
        return support.appendingPathComponent(directory, isDirectory: true)
    }

    private var startupCleanupFailed = false
    #if DEBUG
    private var failNextRemoval = UITestSupport.enabled && ProcessInfo.processInfo.arguments.contains("--fail-first-import-discard")
    #endif

    init() {
        do {
            try AudioImportFiles.reconcileDrafts(in: Self.draftDirectory, recordings: Self.recordingsDirectory)
        } catch {
            startupCleanupFailed = true
            self.error = "Couldn't finish local audio cleanup. Unlock this iPhone, check its storage, then reopen Molterra to retry."
        }
    }

    func prepare(_ source: URL) async {
        guard !busy, draft == nil else {
            error = "Finish or cancel the current import before opening another recording."
            return
        }
        // External Open In URLs must not expose another account's private
        // recordings by pointing back into this application's storage.
        let privateRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].resolvingSymlinksInPath().path + "/"
        guard !source.resolvingSymlinksInPath().path.hasPrefix(privateRoot) else {
            error = "Choose a recording from Notes or Files."
            return
        }
        busy = true; error = nil
        defer { busy = false }
        do { draft = try await AudioImportFiles.prepare(source, in: Self.draftDirectory) }
        catch let problem as MobileError { error = problem.localizedDescription }
        catch { self.error = "Couldn't read this recording. Download it in Files, check that it plays, then try importing it again." }
    }

    @discardableResult func discard() -> Bool {
        guard !busy else { return false }
        if let draft {
            do {
                #if DEBUG
                if failNextRemoval { failNextRemoval = false; throw CocoaError(.fileWriteNoPermission) }
                #endif
                try FileManager.default.removeItem(at: draft.url)
            }
            catch let error as CocoaError where error.code == .fileNoSuchFile { }
            catch {
                self.error = "The audio copy is still on this iPhone. Unlock it, check its storage, then tap Cancel again."
                return false
            }
        }
        draft = nil
        error = nil
        return true
    }

    /// The account is already gone. A failed cleanup must never offer its
    /// retained draft to the next account. Startup retries local cleanup.
    func discardAfterAccountDeletion() -> Bool {
        let removed = discard()
        draft = nil
        presented = false
        return removed && !startupCleanupFailed
    }

    func committed() { draft = nil; error = nil; presented = false }
    func cancel() { if discard() { presented = false } }
}

struct AudioImportPresentation: ViewModifier {
    @ObservedObject var model: AppModel
    @ObservedObject var imports: AudioImportController

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard url.isFileURL else { return }
                model.openAudioImport()
                Task { await model.prepareAudioImport(url) }
            }
            .onChange(of: model.session?.user.id) { _, identity in
                if identity != nil, imports.draft != nil { imports.presented = true }
            }
            .safeAreaInset(edge: .top) {
                if model.session == nil, imports.draft != nil || imports.busy || imports.error != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(imports.busy ? "Opening your recording…" : imports.error ?? "Sign in to choose a workspace for this recording.").font(TypeStyle.body)
                        if !imports.busy { Button("Cancel import") { imports.cancel() }.font(TypeStyle.row) }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Palette.mint)
                }
            }
            .sheet(isPresented: Binding(get: { model.session != nil && imports.presented }, set: { value in
                if value { imports.presented = true } else { imports.cancel() }
            })) { AudioImportView(model: model, imports: imports) }
    }
}

struct AudioImportView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var imports: AudioImportController
    @State private var picker = false
    @State private var consent = false
    @State private var title = ""
    @State private var recordedAt = Date()
    @State private var permission = false
    @State private var player: AVPlayer?
    @State private var preview = false
    @State private var showDiscardError = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PageHeading(title: imports.draft == nil ? "Bring a call into Molterra." : "Review your recording.",
                                subtitle: "Import a recording for notes and memory in your workspace.")
                    if let error = imports.error {
                        Text(error).font(TypeStyle.body).foregroundStyle(Palette.coral).accessibilityIdentifier("import-error")
                    }
                    if imports.busy {
                        ProgressView("Preparing your recording…").frame(maxWidth: .infinity, minHeight: 100)
                    } else if let draft = imports.draft {
                        review(draft)
                    } else {
                        instructions
                        PrimaryButton(title: "Choose audio from Files", icon: "folder") { picker = true }
                            .accessibilityIdentifier("choose-import-audio")
                        Text("M4A, MP3, WAV, AAC or FLAC · Up to 1 GB").font(TypeStyle.caption).foregroundStyle(Palette.soft)
                    }
                }.padding(24)
            }.background(Palette.paper).foregroundStyle(Palette.ink)
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle("Import a recording").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            imports.cancel()
                            showDiscardError = imports.presented && imports.error != nil
                        }.disabled(imports.busy)
                    }
                }
                .interactiveDismissDisabled(imports.busy || imports.draft != nil)
                .alert("Couldn’t remove the audio copy", isPresented: $showDiscardError) {
                    Button("OK") { }
                } message: { Text(imports.error ?? "") }
                .fileImporter(isPresented: $picker, allowedContentTypes: AudioImportFiles.extensions.sorted().compactMap { UTType(filenameExtension: $0) }) { result in
                    switch result {
                    case .success(let url): Task { await model.prepareAudioImport(url) }
                    case .failure: imports.error = "Couldn't open Files. Please try again."
                    }
                }
                .sheet(isPresented: $consent) {
                    ProcessingConsentView(model: model, importing: true) { consent = false }
                }
                .sheet(isPresented: $preview, onDismiss: { player?.pause(); player = nil }) {
                    NavigationStack {
                        VideoPlayer(player: player).onAppear { player?.play() }
                            .navigationTitle("Recording preview").navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { preview = false } } }
                    }
                }
                .onDisappear { player?.pause(); player = nil }
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("From Phone or FaceTime audio", systemImage: "phone.arrow.down.left").font(TypeStyle.section)
            Text("After recording a call with Apple, open Notes → Call Recordings and select the recording. Open its audio options and choose “Save Audio to Files”. Then choose that file here.")
                .font(TypeStyle.reading).lineSpacing(4)
            Text("You can also open a shared audio file in Molterra when the sharing app offers it. Share the audio itself, not the note or transcript.")
                .font(TypeStyle.body).foregroundStyle(Palette.soft)
            Text("Apple’s call recording availability varies by region and language. This imports a completed recording; it does not join a live call.")
                .font(TypeStyle.caption).foregroundStyle(Palette.soft)
        }.surface(Palette.mint.opacity(0.6))
    }

    @ViewBuilder private func review(_ draft: AudioImportDraft) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(draft.originalName, systemImage: "waveform").font(TypeStyle.row).lineLimit(3)
            Text("\(Int(draft.duration / 60)) min \(Int(draft.duration) % 60) sec · \(ByteCountFormatter.string(fromByteCount: draft.byteCount, countStyle: .file))")
                .font(TypeStyle.metadata).foregroundStyle(Palette.soft)
            Button("Listen to recording", systemImage: "play.circle") { player = AVPlayer(url: draft.url); preview = true }
                .font(TypeStyle.row).frame(minHeight: 44)
        }.surface()
        VStack(alignment: .leading, spacing: 16) {
            Text("Conversation details").font(TypeStyle.section)
            TextField("Title (optional)", text: $title).font(TypeStyle.reading).submitLabel(.done)
                .accessibilityIdentifier("import-title")
            Text("Leave the title empty to use Molterra’s suggested meeting title.").font(TypeStyle.caption).foregroundStyle(Palette.soft)
            Hairline()
            DatePicker("Recorded on", selection: $recordedAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                .font(TypeStyle.body)
            Text("Set the original call date so it appears in the right place in your meeting history.").font(TypeStyle.caption).foregroundStyle(Palette.soft)
        }.surface()
        VStack(alignment: .leading, spacing: 10) {
            Label(model.session?.organization.name ?? "Your workspace", systemImage: "building.2").font(TypeStyle.section)
            Text(model.session?.user.email ?? "").font(TypeStyle.metadata).foregroundStyle(Palette.soft)
            Text("The transcript, notes and extracted information will use this workspace’s access and retention settings. Your original file in Notes or Files stays unchanged.")
                .font(TypeStyle.body).foregroundStyle(Palette.soft)
        }.surface(Palette.mint.opacity(0.6))
        Toggle(isOn: $permission) {
            Text("I have permission to upload and process this recording.").font(TypeStyle.body)
        }.accessibilityIdentifier("import-permission")
        if !model.processingAllowed {
            Button("Review AI processing") { consent = true }.font(TypeStyle.row).frame(minHeight: 44)
            Text("Allow AI processing before importing this recording.").font(TypeStyle.caption).foregroundStyle(Palette.soft)
        }
        PrimaryButton(title: "Import to workspace", icon: "arrow.up.doc") {
            player?.pause()
            model.confirmAudioImport(title: title, recordedAt: recordedAt, permission: permission)
        }.disabled(!permission || !model.processingAllowed || model.deletingAccount || model.recordings.activeId != nil)
            .accessibilityIdentifier("confirm-audio-import")
        Text("Keep Molterra open while it syncs. If you’re offline, the recording stays on this iPhone and retries when you reopen the app online.")
            .font(TypeStyle.caption).foregroundStyle(Palette.soft)
        Button("Choose a different recording") {
            guard imports.discard() else { showDiscardError = true; return }
            title = ""; recordedAt = Date(); permission = false; picker = true
        }
            .font(TypeStyle.row).frame(minHeight: 44)
    }
}
