import AVKit
import SwiftUI

struct HomeView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var recordings: RecordingStore
    @ObservedObject var sync: SyncEngine
    @State private var showRecorder = false
    @State private var showConsent = false
    @State private var recordAfterConsent = false
    @State private var selectedEvent: CalendarEvent?
    @State private var showAccount = false
    private var starting: Bool { model.startingRecording }
    private var activeRecording: LocalRecording? { model.recording(for: recordings.activeId) }
    private var captureUnavailable: Bool {
        starting || model.changingAccount || model.deletingRecording
            || (recordings.activeId != nil && activeRecording == nil)
    }
    @Environment(\.dynamicTypeSize) private var typeSize

    private var local: [LocalRecording] {
        guard let session = model.session else { return [] }
        return recordings.items.filter { $0.belongs(to: session, server: model.server) }
    }

    private var hasPendingSync: Bool {
        local.contains { $0.phase != .done && $0.phase != .recovered }
    }

    private var storageStatus: String {
        if hasPendingSync { return "Recordings saved here until sync completes" }
        if local.contains(where: { $0.phase == .recovered }) { return "Recovered audio is stored on this iPhone" }
        return "Connected to your workspace"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack {
                        MolterraWordmark()
                        Spacer()
                        Button { showAccount = true } label: {
                            IdentityMark(name: model.session?.user.fullName ?? "You", person: true, size: 40)
                        }.accessibilityLabel("Account").buttonStyle(TactileButtonStyle()).disabled(starting || model.changingAccount)
                    }.padding(.top, 6)
                    VStack(alignment: .leading, spacing: 12) {
                        Eyebrow(title: Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        Text("Hello, \(model.firstName).")
                            .font(TypeStyle.display).tracking(-0.35).fixedSize(horizontal: false, vertical: true)
                        Text(model.session?.organization.name ?? "Your workspace")
                            .font(TypeStyle.body).foregroundStyle(Palette.soft)
                    }.padding(.top, 4)
                    recordButton
                    Button { model.openAudioImport() } label: {
                        ActionLabel(title: "Import a recording", icon: "arrow.down.doc")
                            .background(Palette.mint.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
                    }.buttonStyle(TactileButtonStyle()).accessibilityIdentifier("import-recording")
                        .disabled(captureUnavailable || recordings.activeId != nil)
                    if !model.processingAllowed && hasPendingSync {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Your recordings are saved here.").font(TypeStyle.row)
                            Text("Review AI processing to send them to your workspace.").font(TypeStyle.body)
                            Button("Review AI processing") { recordAfterConsent = false; showConsent = true }.font(TypeStyle.row)
                        }.surface(Palette.mint)
                    }
                    if let message = recordings.error {
                        Text(message).font(TypeStyle.body).foregroundStyle(Palette.coral).frame(maxWidth: .infinity, alignment: .leading)
                    } else if let message = model.error {
                        RetryMessage(message: message) { Task { await model.reload() } }
                    }
                    VStack(alignment: .leading, spacing: 15) {
                        SectionHeading(title: "Coming up", detail: model.events.isEmpty ? nil : "\(model.events.count) scheduled")
                        if model.events.isEmpty {
                            EmptyState(symbol: "sun.horizon", title: model.loading ? "Finding your meetings…" : "No upcoming meetings", detail: "Your upcoming calendar meetings will appear here. You can record a conversation anytime.")
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(model.events.prefix(6).enumerated()), id: \.element.id) { index, event in
                                    if index > 0 { Hairline().padding(.leading, 64).padding(.vertical, 17) }
                                    eventRow(event)
                                }
                            }.surface()
                        }
                    }
                    if !local.isEmpty {
                        VStack(alignment: .leading, spacing: 15) {
                            SectionHeading(title: "From your iPhone", detail: sync.running ? "Syncing" : "Recent recordings")
                            VStack(spacing: 0) {
                                ForEach(Array(local.prefix(5).enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Hairline().padding(.leading, 60).padding(.vertical, 16) }
                                    NavigationLink { RecordingDetail(itemId: item.id, model: model, store: recordings, sync: sync) } label: {
                                        HStack(spacing: 13) {
                                            IdentityMark(name: model.marks[item.id]?.company ?? item.title, domain: model.marks[item.id]?.domain, symbol: model.marks[item.id]?.company == nil ? "waveform" : nil, size: 44)
                                            VStack(alignment: .leading, spacing: 5) {
                                                Text(item.title).font(TypeStyle.row).foregroundStyle(Palette.ink).lineLimit(2)
                                                Label(MobileError.displayMessage(item.message ?? "Saved on this iPhone"), systemImage: item.phase == .done ? "checkmark" : "arrow.triangle.2.circlepath")
                                                    .font(TypeStyle.caption).foregroundStyle(Palette.soft).lineLimit(2)
                                                if sync.currentId == item.id && sync.progress > 0 { ProgressView(value: sync.progress) }
                                            }
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right").font(TypeStyle.caption).foregroundStyle(Palette.soft)
                                        }
                                    }.buttonStyle(TactileButtonStyle())
                                }
                            }.surface()
                            NavigationLink("All recordings on this iPhone") {
                                RecordingLibrary(model: model, store: recordings, sync: sync)
                            }.font(TypeStyle.row).frame(minHeight: 44)
                        }
                    }
                    VStack(alignment: .leading, spacing: 15) {
                        SectionHeading(title: "Recent notes", detail: "All devices")
                        if model.meetings.isEmpty {
                            EmptyState(symbol: "text.book.closed", title: "No meeting notes yet", detail: "Your meeting notes will be here, connected to the people and companies you work with.")
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(model.meetings.prefix(5).enumerated()), id: \.element.id) { index, meeting in
                                    if index > 0 { Hairline().padding(.leading, 60).padding(.vertical, 16) }
                                    NavigationLink { MeetingNoteView(meetingId: meeting.id, title: meeting.headline, api: model.api) } label: {
                                        HStack(spacing: 13) {
                                            IdentityMark(name: model.marks[meeting.id]?.company ?? meeting.headline, domain: model.marks[meeting.id]?.domain, symbol: model.marks[meeting.id]?.company == nil ? "waveform" : nil, size: 44)
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(meeting.headline).font(TypeStyle.row).foregroundStyle(Palette.ink).lineLimit(2)
                                                if let date = meeting.occurredAt {
                                                    Text(date, format: .dateTime.month(.abbreviated).day()).font(TypeStyle.caption).foregroundStyle(Palette.soft)
                                                }
                                            }
                                            Spacer(minLength: 0)
                                            Image(systemName: "chevron.right").font(TypeStyle.caption).foregroundStyle(Palette.soft)
                                        }
                                    }.buttonStyle(TactileButtonStyle())
                                }
                            }.surface()
                        }
                    }
                    Label(storageStatus, systemImage: "lock")
                        .font(TypeStyle.caption).foregroundStyle(Palette.soft).frame(maxWidth: .infinity).padding(.vertical, 12)
                }.padding(.horizontal, 24).padding(.vertical, 18).padding(.bottom, 20)
            }.background(Palette.paper).foregroundStyle(Palette.ink)
                .toolbar(.hidden, for: .navigationBar)
                .refreshable { await model.syncPending(); await model.reload() }
                .task {
                    #if DEBUG
                    if UITestSupport.recordingPreview && activeRecording != nil { showRecorder = true }
                    #endif
                }
                .fullScreenCover(isPresented: $showRecorder) { RecorderView(store: recordings, model: model) }
                .sheet(isPresented: $showConsent, onDismiss: {
                    if recordAfterConsent && model.processingAllowed { start() }
                    recordAfterConsent = false
                }) {
                    ProcessingConsentView(model: model) { showConsent = false }
                }
                .sheet(isPresented: $showAccount) { AccountView(model: model, recordings: recordings, sync: sync) }
        }
    }

    private var recordButton: some View {
        Button { selectedEvent = nil; begin() } label: {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Eyebrow(title: starting ? "Preparing to record" : activeRecording == nil ? "In person or on the go" : "Recording in progress", color: Palette.mint)
                    Spacer(minLength: 8)
                    Image(systemName: "waveform").font(.title3).foregroundStyle(Palette.mint)
                }
                HStack(alignment: .bottom, spacing: 14) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(starting ? "Starting microphone…" : activeRecording == nil ? "Record a conversation" : "Return to recording")
                            .font(TypeStyle.title).tracking(-0.35).fixedSize(horizontal: false, vertical: true)
                        Text(starting ? "Checking that audio is reaching Molterra." : activeRecording == nil ? "Meeting notes in your workspace." : "Audio is being saved on this iPhone.")
                            .font(TypeStyle.caption).foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 0)
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "mic.fill").font(.system(size: 24, weight: .regular)).frame(width: 58, height: 58)
                            .background(Palette.mint, in: Circle()).foregroundStyle(Palette.teal)

                    }
                }
            }.padding(24).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.teal, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }.buttonStyle(TactileButtonStyle()).disabled(captureUnavailable).accessibilityIdentifier("record-conversation")
    }

    private func eventRow(_ event: CalendarEvent) -> some View {
        HStack(alignment: .center, spacing: 13) {
            IdentityMark(name: model.marks[event.id]?.company ?? event.displayTitle, domain: model.marks[event.id]?.domain, symbol: model.marks[event.id]?.company == nil ? "calendar" : nil)
            VStack(alignment: .leading, spacing: 6) {
                Text(event.displayTitle).font(TypeStyle.row).lineLimit(3)
                if let date = event.startTime { Text(date, format: .dateTime.weekday(.abbreviated).hour().minute()).font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                if let location = event.location, !location.isEmpty { Text(location).font(TypeStyle.caption).foregroundStyle(Palette.soft).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Button { selectedEvent = event; begin() } label: {
                Image(systemName: "mic").font(.body).frame(width: 44, height: 44)
                    .background(Palette.mint.opacity(0.6), in: Circle()).foregroundStyle(Palette.teal)
            }.accessibilityLabel("Record \(event.displayTitle)").disabled(captureUnavailable).buttonStyle(TactileButtonStyle())
        }
    }

    private func begin() {
        guard !captureUnavailable else { return }
        if activeRecording != nil { showRecorder = true }
        else if model.processingAllowed { start() }
        else { recordAfterConsent = true; showConsent = true }
    }
    private func start() {
        guard !captureUnavailable, let session = model.session else { return }
        let event = selectedEvent
        Task {
            do { if try await model.startRecording(event: event, for: session) { showRecorder = true } }
            catch {
                guard model.session?.user.id == session.user.id, model.session?.organization.id == session.organization.id,
                      !model.changingAccount else { return }
                let action = event.map { "tap the microphone beside “\($0.displayTitle)”" } ?? "tap “Record a conversation”"
                recordings.error = "\(error.localizedDescription) To start again, \(action)."
            }
        }
    }
}
