import AVFoundation
import Combine
import Foundation

@MainActor
final class RecordingStore: NSObject, ObservableObject, RecordingSyncStore {
    @Published private(set) var items: [LocalRecording] = []
    @Published private(set) var activeId: UUID?
    @Published private(set) var paused = false
    @Published private(set) var resuming = false
    @Published private(set) var elapsed: TimeInterval = 0
    private var level: Float = 0
    var microphoneLevel: Float {
        guard !paused else { return 0 }
        #if DEBUG
        if UITestSupport.enabled && UITestSupport.recordingPreview {
            return UITestSupport.microphoneLevel(at: ProcessInfo.processInfo.systemUptime)
        }
        #endif
        return recorder?.snapshot().1 ?? level
    }
    @Published var error: String?
    private let directory: URL
    private var recorder: AudioCapture?
    let live = LiveAssistance()
    private var liveAPI: APIClient?
    private var meter: AnyCancellable?
    private var progress: CaptureProgress?
    private var starting = false
    private var observers: [NSObjectProtocol] = []

    override init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if DEBUG
        directory = support.appendingPathComponent(UITestSupport.enabled ? "UITestRecordings" : "Recordings", isDirectory: true)
        #else
        directory = support.appendingPathComponent("Recordings", isDirectory: true)
        #endif
        super.init()
        do {
            #if DEBUG
            // Every UI launch owns disposable fixture files, never real recordings.
            if UITestSupport.enabled && FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
            #endif
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var url = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            #if DEBUG
            if UITestSupport.enabled && UITestSupport.unreadableRecording {
                let id = UUID().uuidString
                try Data("{truncated".utf8).write(to: directory.appendingPathComponent("\(id).json"))
                try Data("fixture audio".utf8).write(to: directory.appendingPathComponent("\(id).m4a"))
            }
            #endif
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for file in files where file.pathExtension == "json" {
                // One damaged sidecar must not hide every other recording.
                do {
                    var item = try Wire.decoder().decode(LocalRecording.self, from: Data(contentsOf: file))
                    if item.phase == .recording {
                        item.phase = .failed
                        item.message = "This recording was interrupted. Listen to the saved audio, then tap “Retry sync” to upload it."
                    }
                    items.append(item)
                } catch { self.error = "A recording couldn't be opened. Its files are still saved on this iPhone." }
            }
            items.sort { $0.createdAt > $1.createdAt }
        } catch { self.error = error.localizedDescription }

        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            if type == .began { Task { @MainActor in self?.pauseForInterruption() } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                Task { @MainActor in self?.pauseForInterruption() }
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] note in
            guard let engine = note.object as? AVAudioEngine else { return }
            Task { @MainActor in
                guard let self, let recorder = self.recorder, recorder.owns(engine), !recorder.isRunning else { return }
                // start() owns its bounded re-arm and readiness check. Do not
                // race it with a second start or tear it down before recovery.
                if self.starting || self.resuming { return }
                self.stop(failure: "The microphone configuration changed. Any captured audio is saved; start a new recording to continue.")
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.stop(failure: "Audio was interrupted by iOS. Check any saved audio before starting a new recording.")
            }
        })
    }

    #if DEBUG
    func installDeletionPreview(session: Session, server: URL) {
        for index in 1...6 {
            var item = LocalRecording(id: UUID(), userId: session.user.id, orgId: session.organization.id,
                server: server.absoluteString, title: "Saved recording \(index)", createdAt: Date().addingTimeInterval(Double(-index * 60)), eventId: nil)
            item.phase = .failed
            if index == 1 { item.meetingId = UUID(uuidString: "00000000-0000-0000-0000-000000000003")! }
            do {
                try Data("disposable fixture audio".utf8).write(to: audioURL(item))
                try save(item)
                if index == 1 && UITestSupport.missingSidecar {
                    try FileManager.default.removeItem(at: directory.appendingPathComponent("\(item.id.uuidString).json"))
                }
            } catch { self.error = error.localizedDescription }
        }
        items.sort { $0.createdAt > $1.createdAt }
    }

    func installSyncPreview(session: Session, server: URL) {
        var item = LocalRecording(id: UUID(uuidString: "00000000-0000-0000-0000-000000000010")!,
            userId: session.user.id, orgId: session.organization.id, server: server.absoluteString,
            title: "In-person conversation", createdAt: Date(), eventId: nil)
        item.phase = .processing
        item.uploadId = UUID(uuidString: "00000000-0000-0000-0000-000000000009")!
        items = [item]
    }

    func installPreview(session: Session, server: URL) {
        // Deterministic UI layout only: never opens a microphone or uploads audio.
        let item = LocalRecording(id: UUID(), userId: session.user.id, orgId: session.organization.id,
            server: server.absoluteString, title: "Figma · Onsite pilot", createdAt: Date(), eventId: nil)
        items = [item]; activeId = item.id; elapsed = 127; level = 0.55
        live.installPreview()
    }
    #endif

    func audioURL(_ item: LocalRecording) -> URL { directory.appendingPathComponent(item.filename) }

    func importAudio(_ draft: AudioImportDraft, session: Session, server: URL, title: String, recordedAt: Date) throws {
        let item = try AudioImportFiles.commit(draft, session: session, server: server, title: title, recordedAt: recordedAt, in: directory)
        items.append(item)
        items.sort { $0.createdAt > $1.createdAt }
    }

    func save(_ item: LocalRecording) throws {
        let url = directory.appendingPathComponent("\(item.id.uuidString).json")
        try Wire.encoder().encode(item).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item }
        else { items.insert(item, at: 0) }
    }

    func start(session: Session, server: URL, event: CalendarEvent?, api: APIClient) async throws {
        guard activeId == nil, !starting else { return }
        starting = true
        defer { starting = false }
        guard ["owner", "admin", "member"].contains(session.role) else {
            throw MobileError.message("Recording requires a member account in this workspace.")
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            throw MobileError.message("Allow microphone access in iPhone Settings → Molterra to record a meeting.")
        }
        let audio = AVAudioSession.sharedInstance()
        var item = LocalRecording(id: UUID(), userId: session.user.id, orgId: session.organization.id, server: server.absoluteString,
                                  title: event?.displayTitle ?? "In-person conversation", createdAt: Date(), eventId: event?.id)
        let url = audioURL(item)
        var capture: AudioCapture?
        do {
            try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
            guard audio.isInputAvailable, !audio.currentRoute.inputs.isEmpty else {
                throw MobileError.message("The microphone is unavailable. End any call or screen recording, then try again.")
            }
            let recording = try AudioCapture(url: url)
            capture = recording
            try save(item)
            recorder = recording
            activeId = item.id
            paused = false
            elapsed = 0
            // Home keeps its starting state until actual audio has been saved.
            // Reserve ownership before awaiting so interruptions can stop this capture.
            try await recording.start()
            guard activeId == item.id, recorder === recording else {
                throw MobileError.message(self.error ?? "Recording was interrupted. Start a new recording when you’re ready.")
            }
            liveAPI = api
            live.start(api: api, capture: recording, fresh: true)
            self.error = nil
            elapsed = recording.snapshot().0
            progress = CaptureProgress(duration: recording.snapshot().0, now: ProcessInfo.processInfo.systemUptime)
            meter = Timer.publish(every: 0.15, on: .main, in: .common).autoconnect().sink { [weak self] _ in
                guard let self, let recorder = self.recorder else { return }
                let (duration, power, failure) = recorder.snapshot()
                // Only the small waveform view refreshes at animation cadence.
                // Workspace lists and recording controls need the clock once a second.
                if Int(duration) != Int(self.elapsed) { self.elapsed = duration }
                self.level = self.paused ? 0 : power
                if let failure { self.stop(failure: failure); return }
                if self.progress?.stalled(duration: duration, now: ProcessInfo.processInfo.systemUptime, paused: self.paused) == true {
                    self.stop(failure: "The microphone stopped sending audio. Any captured audio is saved; start a new recording to continue.")
                    return
                }
                if self.elapsed >= 3 * 60 * 60 {
                    self.stop()
                    self.error = "Three hours of audio have been saved. Start a new recording to continue."
                }
            }
        } catch {
            let message = captureMessage(error, operation: "start")
            if activeId == item.id { stop(failure: message) }
            else {
                capture?.stop()
                if !items.contains(where: { $0.id == item.id && $0.phase != .recording }) {
                    item.phase = .failed
                    item.message = message
                    try? save(item)
                }
            }
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            throw MobileError.message(message)
        }
    }

    func togglePause() async throws {
        #if DEBUG
        if UITestSupport.enabled && UITestSupport.recordingPreview {
            if paused && UITestSupport.recordingFailure {
                stop(failure: "The microphone couldn’t resume. Start a new recording.")
            } else { paused.toggle() }
            return
        }
        #endif
        guard let recorder, !resuming else { return }
        if paused {
            resuming = true
            defer { resuming = false }
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                try await recorder.start()
                guard self.recorder === recorder, activeId != nil else {
                    throw MobileError.message(error ?? "Recording was interrupted. Start a new recording when you’re ready.")
                }
            } catch {
                let message = captureMessage(error, operation: "resume")
                stop(failure: message)
                throw MobileError.message(message)
            }
            progress = CaptureProgress(duration: recorder.snapshot().0, now: ProcessInfo.processInfo.systemUptime)
            if let liveAPI { live.start(api: liveAPI, capture: recorder, fresh: false) }
            error = nil
        } else { recorder.pause(); live.pause() }
        paused.toggle()
    }

    private func pauseForInterruption() {
        guard activeId != nil else { return }
        recorder?.pause()
        live.pause()
        paused = true
        error = "Recording paused after an audio interruption. Tap “Resume” when you’re ready."
    }

    func stop(failure: String? = nil) {
        guard let id = activeId, var item = items.first(where: { $0.id == id }) else { return }
        item.duration = max(recorder?.snapshot().0 ?? 0, elapsed)
        elapsed = item.duration
        // Clear before stop() can deliver a delegate callback.
        activeId = nil
        live.stop()
        recorder?.stop()
        recorder = nil
        liveAPI = nil
        meter = nil
        progress = nil
        paused = false
        level = 0
        item.phase = item.duration > 0 ? .queued : .failed
        item.message = failure ?? (item.duration > 0 ? nil : "No audio was captured. Start a new recording.")
        if let failure { self.error = failure }
        do { try save(item) } catch { self.error = "Your audio is saved, but its sync record couldn't be updated. Reopen Molterra to recover it." }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func captureMessage(_ error: Error, operation: String) -> String {
        let details = error as NSError
        guard details.domain == "com.apple.coreaudio.avfaudio" || details.domain == NSOSStatusErrorDomain else {
            return error.localizedDescription
        }
        return "The microphone couldn’t \(operation) (audio error \(details.code)). End any call or screen recording, then start a new recording."
    }

    func removeAudio(_ item: LocalRecording) throws {
        let url = audioURL(item)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func hasUnattributedFiles() throws -> Bool {
        try RecordingInventory.hasUnattributedFiles(in: directory, known: items)
    }

    func delete(_ item: LocalRecording) throws {
        guard activeId != item.id else { throw MobileError.message("Finish this recording before removing it.") }
        try RecordingInventory.remove(item, from: directory)
        items.removeAll { $0.id == item.id }
    }
}
