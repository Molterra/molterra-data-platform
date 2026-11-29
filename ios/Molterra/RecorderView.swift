import AVKit
import SwiftUI

struct RecorderView: View {
    @ObservedObject var store: RecordingStore
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var resolvedMark: CompanyMark?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var item: LocalRecording? { model.recording(for: store.activeId) }
    private var controlLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
    }
    private var mark: CompanyMark? { item.flatMap { model.marks[$0.eventId ?? $0.id] } ?? resolvedMark }

    var body: some View {
        if model.session != nil && !model.changingAccount && (store.activeId == nil || item != nil) {
            recorderContent
        } else {
            Color.clear.task { dismiss() }
        }
    }

    private var recorderContent: some View {
        ScrollView {
            VStack(spacing: 26) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44).background(.white.opacity(0.75), in: Circle()) }
                        .accessibilityLabel("Keep recording and return to meetings").buttonStyle(TactileButtonStyle())
                    Spacer()
                    MolterraWordmark(size: 24)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                }
                VStack(spacing: 16) {
                    IdentityMark(name: mark?.company ?? item?.title ?? "Conversation", domain: mark?.domain, symbol: mark?.company == nil ? "waveform" : nil, size: 56)
                    Text(item?.title ?? (store.error == nil ? "Conversation saved" : "Recording stopped")).font(TypeStyle.title).tracking(-0.35)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity).padding(.vertical, 6)
                VStack(spacing: 20) {
                    HStack(spacing: 7) {
                        Circle().fill(store.paused ? Palette.mint : Color(red: 0.95, green: 0.64, blue: 0.47)).frame(width: 6, height: 6)
                        Eyebrow(title: store.activeId == nil ? "Stopped" : store.resuming ? "Resuming…" : store.paused ? "Paused" : "Recording", color: Palette.mint)
                    }
                    Text(Duration.seconds(store.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                        .font(TypeStyle.timer).monospacedDigit().tracking(-0.5)
                        .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText()).accessibilityLabel("Recorded duration")
                    RecordingWaveform(store: store, paused: store.paused, recording: store.activeId != nil)
                    Label(store.elapsed > 0 ? "Saved securely on this iPhone" : store.activeId == nil ? "No audio was captured" : "Waiting for microphone audio", systemImage: "waveform")
                        .font(TypeStyle.caption).foregroundStyle(Palette.mint)
                }.padding(24).frame(maxWidth: .infinity).foregroundStyle(.white)
                    .background(Palette.teal, in: RoundedRectangle(cornerRadius: 22))
                LiveListeningPanel(live: store.live)
                if let error = store.error { Text(error).font(TypeStyle.metadata).foregroundStyle(Palette.coral) }
                Text("Your transcript and notes will sync to \(model.session?.organization.name ?? "your workspace") when you finish.")
                    .font(TypeStyle.caption).foregroundStyle(Palette.soft).multilineTextAlignment(.center).lineSpacing(4)
            }.padding(24)
        }.background(Palette.paper).foregroundStyle(Palette.ink)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Hairline()
                controlLayout {
                    Button {
                        Task {
                            guard model.recording(for: store.activeId) != nil else { return }
                            do { try await store.togglePause() } catch { store.error = error.localizedDescription }
                        }
                    } label: {
                        ActionLabel(title: store.resuming ? "Resuming…" : store.paused ? "Resume" : "Pause", icon: store.paused ? "play.fill" : "pause.fill")
                            .foregroundStyle(Palette.ink).background(.white, in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(TactileButtonStyle()).disabled(store.activeId == nil || store.resuming)
                    PrimaryButton(title: store.activeId == nil ? "Done" : "Finish", icon: "stop.fill") {
                        if item != nil { store.stop() }
                        dismiss()
                        Task { await model.syncPending(); await model.reload() }
                    }.disabled(store.resuming)
                }.padding(.horizontal, 24).padding(.vertical, 14)
            }.background(Palette.paper)
        }
        .modifier(InsightPresentation(live: store.live, api: model.api, isRecorder: true))
        .onAppear { store.live.presentingRecorder = true }
        .onDisappear { store.live.presentingRecorder = false }
        .task(id: item?.title) {
            resolvedMark = nil
            guard let item, mark?.domain == nil else { return }
            let result = try? await model.api.resolveBrands([BrandRequest(key: "recording", title: item.title)])
            guard !Task.isCancelled else { return }
            resolvedMark = result?["recording"]
        }
    }
}

struct LiveListeningPanel: View {
    @ObservedObject var live: LiveAssistance
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeading(title: "From your workspace")
            Text(live.status).font(TypeStyle.caption).foregroundStyle(Palette.soft)
            if let card = live.insight {
                Button { live.openedInsight = card } label: {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Image(systemName: "text.quote").foregroundStyle(Palette.blue)
                            Eyebrow(title: card.title, color: Palette.blue)
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Palette.blue)
                        }
                        Text("“\(card.quote)”").font(TypeStyle.reading).lineSpacing(5).foregroundStyle(Palette.ink)
                        HStack(spacing: 9) {
                            IdentityMark(name: card.sourceTitle ?? "Source", domain: BrandIdentity.domain(card.domain, or: BrandIdentity.providerDomain(card.provider)), symbol: "doc.text", size: 28)
                            Text(card.sourceTitle ?? "Open source").font(TypeStyle.caption).foregroundStyle(Palette.soft).lineLimit(2)
                        }
                    }.surface(Palette.lavender)
                }.buttonStyle(TactileButtonStyle()).accessibilityIdentifier("live-insight")
            }
            if !live.transcript.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(title: "Live transcript")
                    Text(live.transcript).font(TypeStyle.body).lineSpacing(5).lineLimit(4)
                }.padding(.vertical, 4)
            }
            Hairline()
            Toggle(isOn: Binding(get: { live.alertsEnabled }, set: { enabled in Task { await live.setAlerts(enabled) } })) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Insight notifications").font(TypeStyle.row)
                    Text("Details stay private on your lock screen.").font(TypeStyle.caption).foregroundStyle(Palette.soft)
                }
            }.tint(Palette.olive).accessibilityLabel("Notify me of useful details")

        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InsightPresentation: ViewModifier {
    @ObservedObject var live: LiveAssistance
    let api: APIClient
    var isRecorder = false
    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { live.presentingRecorder == isRecorder ? live.openedInsight : nil }, set: { live.openedInsight = $0 })) { card in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        Eyebrow(title: "From your workspace", color: Palette.blue)
                        Text(card.title).font(TypeStyle.title).tracking(-0.35).fixedSize(horizontal: false, vertical: true)
                        Text("“\(card.quote)”").font(TypeStyle.quote).lineSpacing(5).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Hairline()
                        HStack(spacing: 13) {
                            IdentityMark(name: card.sourceTitle ?? "Source", domain: BrandIdentity.domain(card.domain, or: BrandIdentity.providerDomain(card.provider)), symbol: "doc.text", size: 48)
                            VStack(alignment: .leading, spacing: 5) {
                                Eyebrow(title: "Original source")
                                Text(card.sourceTitle ?? "Workspace source").font(TypeStyle.row)
                            }
                        }
                        if let url = card.url {
                            Link(destination: url) { sourceButton }.buttonStyle(TactileButtonStyle())
                        }
                        if let id = card.meetingId {
                            NavigationLink { MeetingNoteView(meetingId: id, title: card.sourceTitle ?? "Meeting", api: api) } label: { sourceButton }.buttonStyle(TactileButtonStyle())
                        }
                        Text("Quoted from an existing workspace record. Open the source for its date and full context.").font(TypeStyle.caption).foregroundStyle(Palette.soft).lineSpacing(4)
                    }.padding(28)
                }.background(Palette.paper).foregroundStyle(Palette.ink)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { live.openedInsight = nil }.font(TypeStyle.row) } }
            }.tint(Palette.teal).presentationDragIndicator(.visible)
        }
    }
    private var sourceButton: some View {
        ActionLabel(title: "Open original source", icon: "arrow.up.right")
            .background(Palette.teal, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
    }
}

struct RecordingDetail: View {
    let itemId: UUID
    @ObservedObject var model: AppModel
    @ObservedObject var store: RecordingStore
    @ObservedObject var sync: SyncEngine
    @State private var title = ""
    @State private var player: AVPlayer?
    @State private var confirmDelete = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    private var item: LocalRecording? { model.recording(for: itemId) }

    var body: some View {
        ScrollView {
            if let item {
                VStack(alignment: .leading, spacing: 24) {
                    IdentityMark(name: model.marks[item.id]?.company ?? item.title, domain: model.marks[item.id]?.domain, symbol: model.marks[item.id]?.company == nil ? "waveform" : nil, size: 56)
                    Text(item.title).font(TypeStyle.display).tracking(-0.35).fixedSize(horizontal: false, vertical: true)
                    Text(item.createdAt, format: .dateTime.month().day().hour().minute()).font(TypeStyle.body).foregroundStyle(Palette.soft)
                    Label(MobileError.displayMessage(item.message ?? "Saved on this iPhone"), systemImage: item.phase == .done ? "checkmark.circle" : "waveform")
                        .foregroundStyle(Palette.olive)
                    if sync.currentId == item.id { ProgressView(value: sync.progress) }
                    if item.phase != .done && item.phase != .recording && !sync.running {
                        if let player, let playingItem = player.currentItem {
                            VideoPlayer(player: player).frame(height: 90)
                                .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: playingItem).receive(on: DispatchQueue.main)) { _ in
                                    stopPlayback(player)
                                }
                                .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: playingItem).receive(on: DispatchQueue.main)) { _ in
                                    stopPlayback(player)
                                }
                                .onReceive(playingItem.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                                    if status == .failed { stopPlayback(player) }
                                }
                                .onDisappear { stopPlayback(player) }
                        }
                        else {
                            Button("Listen to saved audio", systemImage: "play.circle") {
                                do {
                                    try AVAudioSession.sharedInstance().setCategory(.playback)
                                    try AVAudioSession.sharedInstance().setActive(true)
                                    let value = AVPlayer(url: store.audioURL(item)); player = value; value.play()
                                } catch { self.error = error.localizedDescription }
                            }.disabled(store.activeId != nil || model.startingRecording)
                        }
                    }
                    if item.uploadId == nil && item.workspaceDeletionPending != true && item.phase != .recording && item.phase != .recovered && !sync.running {
                        TextField("Conversation title", text: $title).font(TypeStyle.reading).padding(16).background(.white, in: RoundedRectangle(cornerRadius: 14))
                        Button("Save title") {
                            var updated = item
                            updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !updated.title.isEmpty else { return }
                            updated.inferTitle = false
                            do { try store.save(updated) } catch { self.error = error.localizedDescription }
                        }
                    }
                    if item.workspaceDeleted != true && item.workspaceDeletionPending != true && (item.phase == .failed || item.phase == .queued) {
                        PrimaryButton(title: "Retry sync", icon: "arrow.clockwise") {
                            stopPlayback()
                            Task { await model.syncPending(retry: item.id); await model.reload() }
                        }.disabled(sync.running || !model.processingAllowed || model.deletingAccount || model.deletingRecording)
                        if !model.processingAllowed { Text("Allow AI processing in Account before syncing this recording.").font(TypeStyle.metadata).foregroundStyle(Palette.soft) }
                    }
                    if let meetingId = item.meetingId, item.workspaceDeleted != true {
                        NavigationLink { MeetingNoteView(meetingId: meetingId, title: item.title, api: model.api) } label: {
                            ActionLabel(title: "Open meeting note", icon: "arrow.right").background(.white, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    if let error { Text(error).font(TypeStyle.metadata) }
                    Text(item.phase == .recovered ? "You can listen to this recovered recording or remove it from this iPhone. Import the audio again if you want to sync it." : item.workspaceDeleted == true ? "This meeting has been deleted from your workspace. You can remove the remaining local copy below." : item.workspaceDeletionPending == true ? "Workspace deletion hasn’t finished. Try “Delete meeting” again, or remove only the copy on this iPhone." : item.phase == .done ? "Your transcript is saved in your Molterra workspace. Removing the local entry below keeps the workspace meeting." : "Keep Molterra open while your recording uploads. If you go offline, your recording stays on this iPhone. Sync resumes automatically when you’re connected and Molterra is open.")
                        .font(TypeStyle.metadata).foregroundStyle(Palette.soft)
                    Button(model.deletingRecording ? "Removing…" : "Remove from this iPhone", role: .destructive) { confirmDelete = true }
                        .disabled(model.deletingRecording || model.deletingAccount || store.activeId == item.id)
                        .frame(minHeight: 44).accessibilityIdentifier("remove-local-recording")
                    if let meetingId = item.meetingId, item.workspaceDeleted != true {
                        DeleteMeetingButton(meetingId: meetingId) { stopPlayback(); dismiss() }
                            .frame(minHeight: 44)
                    }
                }.padding(24)
                .onAppear { title = item.title }
            }
        }.background(Palette.paper).foregroundStyle(Palette.ink).navigationTitle("Recording").navigationBarTitleDisplayMode(.inline)
            .alert("Remove this recording from your iPhone?", isPresented: $confirmDelete) {
                Button("Remove", role: .destructive) {
                    stopPlayback()
                    Task {
                        do { try await model.removeLocalRecording(itemId); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
                Button("Keep", role: .cancel) { }
            } message: { Text("Any audio that hasn’t synced will be lost. This stops further uploads from this iPhone. Anything already sent to your workspace stays there; use “Delete meeting” to remove the workspace meeting.") }
            .onChange(of: model.startingRecording) { _, starting in
                if starting { stopPlayback() }
            }
            .onDisappear { stopPlayback() }
    }

    private func stopPlayback(_ expected: AVPlayer? = nil) {
        guard let player, expected == nil || player === expected else { return }
        player.pause()
        self.player = nil
        // Recording can claim the shared route before SwiftUI delivers a disappearance.
        let session = AVAudioSession.sharedInstance()
        if store.activeId == nil && session.category == .playback {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

struct RecordingLibrary: View {
    @ObservedObject var model: AppModel
    @ObservedObject var store: RecordingStore
    @ObservedObject var sync: SyncEngine
    private var items: [LocalRecording] {
        guard let session = model.session else { return [] }
        return store.items.filter { $0.belongs(to: session, server: model.server) }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                PageHeading(title: "On this iPhone", subtitle: "Manage every recording saved on this device.")
                if items.isEmpty {
                    EmptyState(symbol: "waveform", title: "No recordings on this iPhone", detail: "Synced meetings are still available in Meetings.")
                }
                ForEach(items) { item in
                    NavigationLink { RecordingDetail(itemId: item.id, model: model, store: store, sync: sync) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(item.title).font(TypeStyle.row)
                            Text(item.createdAt, format: .dateTime.month().day().hour().minute()).font(TypeStyle.caption).foregroundStyle(Palette.soft)
                        }.frame(maxWidth: .infinity, alignment: .leading).surface()
                    }.buttonStyle(TactileButtonStyle())
                }
            }.padding(24)
        }.background(Palette.paper).foregroundStyle(Palette.ink).navigationTitle("Recordings").navigationBarTitleDisplayMode(.inline)
    }
}

struct DeleteMeetingButton: View {
    let meetingId: UUID
    let onDeleted: () -> Void
    @EnvironmentObject private var model: AppModel
    @State private var confirm = false
    @State private var error: String?
    @State private var deleting = false
    var body: some View {
        if let role = model.session?.role, ["owner", "admin", "member"].contains(role) {
            Button(role: .destructive) { error = nil; confirm = true } label: {
                Label(deleting ? "Deleting…" : "Delete meeting", systemImage: "trash")
            }.accessibilityIdentifier("delete-meeting")
                .disabled(model.deletingRecording || model.deletingAccount)
                .alert(error == nil ? "Delete this meeting?" : "Couldn’t delete this meeting", isPresented: $confirm) {
                    if error != nil {
                        Button("OK") { error = nil }
                    } else {
                        Button("Delete meeting", role: .destructive) {
                            Task {
                                deleting = true
                                defer { deleting = false }
                                do { try await model.deleteMeeting(meetingId); onDeleted() }
                                catch { self.error = error.localizedDescription; confirm = true }
                            }
                        }
                        Button("Keep meeting", role: .cancel) { }
                    }
                } message: {
                    Text(error ?? "This removes the meeting and transcript from your workspace and its recordings on this iPhone. Existing tasks and company memory are kept.")
                }
        }
    }
}

struct TranscriptView: View {
    @Environment(\.workspaceRevision) private var revision
    let meetingId: UUID
    let title: String
    let api: APIClient
    @State private var segments: [Segment] = []
    @State private var loading = true
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(title).font(TypeStyle.title).tracking(-0.35).fixedSize(horizontal: false, vertical: true)
                Eyebrow(title: "Transcript")
                if loading { ProgressView() }
                if let error { Text(error).font(TypeStyle.body) }
                if !loading && segments.isEmpty && error == nil { Text("Your transcript will appear here when it's ready.").foregroundStyle(Palette.soft) }
                ForEach(segments.filter(\.isFinal)) { segment in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            if let speaker = segment.speaker { Text(speaker).font(TypeStyle.row).foregroundStyle(Palette.ink) }
                            Spacer(minLength: 12)
                            Text(Duration.seconds(Double(segment.startMs) / 1000).formatted(.time(pattern: .minuteSecond)))
                                .font(TypeStyle.caption.monospacedDigit()).foregroundStyle(Palette.soft)
                        }
                        ReadingText(text: segment.text)
                    }.padding(.vertical, 4)
                }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.background(Palette.paper).foregroundStyle(Palette.ink).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if segments.contains(where: \.isFinal) {
                        ShareLink(item: NoteExport.transcript(title: title, segments: segments)) { Label("Share transcript", systemImage: "square.and.arrow.up") }
                    }
                }
            }.task(id: WorkspaceRefresh(query: meetingId.uuidString, revision: revision)) { await load() }.refreshable { await load() }
    }
    private func load() async {
        loading = true
        defer { loading = false }
        do { segments = try await api.get("/meetings/\(meetingId)/segments"); error = nil }
        catch { self.error = error.localizedDescription }
    }
}
