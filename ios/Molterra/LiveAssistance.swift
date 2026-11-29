import Combine
import Foundation
import OSLog
import UserNotifications

@MainActor
final class LiveAssistance: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var status = "Live assistance connects when you start recording."
    @Published private(set) var transcript = ""
    @Published private(set) var insight: LiveInsight?
    @Published var openedInsight: LiveInsight?
    @Published private(set) var alertsEnabled = false
    private let log = Logger(subsystem: "co.molterra.ios", category: "live-insight")
    private var generation = UUID()
    private var worker: Task<Void, Never>?
    private var query: Task<Void, Never>?
    private var queryID: UUID?
    private var insightAt = Date.distantPast
    private var expiry: Task<Void, Never>?
    var presentingRecorder = false
    private var socket: URLSessionWebSocketTask?
    private var transport: URLSession?
    private var speech: [(Date, String)] = []
    private var lastQuery = Date.distantPast
    private var budget = InsightBudget()
    private var currentNotification: String?

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    #if DEBUG
    func installPreview() {
        status = "Listening for useful context"
        transcript = "What did we agree the pilot would include?"
        insight = LiveInsight(title: "Previously agreed", quote: "The pilot includes 48 seats and begins on September 21.",
            sourceTitle: "Figma · Pilot brief", sourceUrl: "/notes/call/00000000-0000-0000-0000-000000000003", provider: "google_drive",
            domain: "figma.com", kind: "decision", updatedAt: nil, trigger: transcript)
    }
    #endif

    func start(api: APIClient, capture: AudioCapture, fresh: Bool) {
        disconnect()
        if fresh { budget = InsightBudget(); alertsEnabled = false }
        let stamp = generation
        status = "Connecting to live assistance…"
        worker = Task { [weak self] in
            guard let self else { return }
            var failures = 0
            while !Task.isCancelled && self.generation == stamp {
                do {
                    let data = try await api.request("/api/mobile/listening", method: "POST")
                    let grant = try Wire.decoder().decode(ListeningGrant.self, from: data)
                    try Task.checkCancellation()
                    guard self.generation == stamp, grant.expiresIn > 0 else { return }
                    var url = URLComponents(string: "wss://api.deepgram.com/v1/listen")!
                    url.queryItems = ["model": "nova-3", "language": "multi", "encoding": "linear16",
                        "sample_rate": "16000", "channels": "1", "smart_format": "true", "punctuate": "true",
                        "interim_results": "true", "endpointing": "500", "diarize": "true", "mip_opt_out": "true"]
                        .map { URLQueryItem(name: $0.key, value: $0.value) }
                    url.queryItems! += grant.keyterms.map { URLQueryItem(name: "keyterm", value: $0) }
                    var request = URLRequest(url: url.url!)
                    request.setValue("Bearer \(grant.accessToken)", forHTTPHeaderField: "Authorization")
                    let config = URLSessionConfiguration.ephemeral
                    config.urlCache = nil
                    config.timeoutIntervalForRequest = 15
                    let session = URLSession(configuration: config)
                    self.transport = session
                    let socket = session.webSocketTask(with: request)
                    self.socket = socket
                    socket.resume()
                    let subscription = capture.stream()
                    defer { subscription.finish() }
                    let receiver = Task { [weak self] in
                        while !Task.isCancelled {
                            let message = try await socket.receive()
                            let bytes: Data
                            switch message { case .data(let data): bytes = data; case .string(let text): bytes = Data(text.utf8); @unknown default: continue }
                            if let result = try? Wire.decoder().decode(SpeechResult.self, from: bytes) {
                                self?.receive(result, api: api, stamp: stamp)
                            }
                        }
                    }
                    defer { receiver.cancel(); socket.cancel(with: .goingAway, reason: nil); session.invalidateAndCancel() }
                    var previousSequence: UInt64?
                    for await frame in subscription.frames {
                        try Task.checkCancellation()
                        guard self.generation == stamp else { return }
                        if let previousSequence, frame.sequence != previousSequence + 1 {
                            // Never stitch distant speech together after dropped
                            // live frames. Reconnect with an empty context.
                            throw MobileError.message("Live audio fell behind")
                        }
                        previousSequence = frame.sequence
                        try await socket.send(.data(frame.bytes))
                    }
                    return
                } catch {
                    guard !Task.isCancelled, self.generation == stamp else { return }
                    self.cancelQuery(); self.speech = []; self.transcript = ""
                    failures += 1
                    self.status = "Recording safely · live assistance reconnecting"
                    if failures >= 4 {
                        self.status = "Recording safely · live assistance unavailable"
                        return
                    }
                    try? await Task.sleep(for: .seconds(Double(failures) * 5))
                }
            }
        }
    }

    private func receive(_ result: SpeechResult, api: APIClient, stamp: UUID) {
        guard generation == stamp, result.type == "Results", let alternative = result.channel?.alternatives.first else { return }
        status = "Listening for useful context"
        let text = alternative.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        transcript = text
        guard result.isFinal == true else { return }
        guard alternative.confidence >= 0.88 else {
            // An uncertain name/number should not trigger retrieval against the
            // previous, apparently confident conversation context.
            log.info("outcome=silent_low_confidence evaluated=0")
            speech = []; cancelQuery(); insight = nil; clearNotification()
            return
        }
        let now = Date()
        if now.timeIntervalSince(insightAt) > 45 { insight = nil; clearNotification() }
        speech.append((now, text))
        speech.removeAll { now.timeIntervalSince($0.0) > 45 }
        if speech.count > 24 { speech.removeFirst(speech.count - 24) }
        guard query == nil, now.timeIntervalSince(lastQuery) >= 12 else { return }
        lastQuery = now
        let window = String(speech.map(\.1).joined(separator: " ").suffix(2400))
        let queryStamp = UUID()
        queryID = queryStamp
        query = Task { [weak self] in
            guard let self else { return }
            defer { if self.queryID == queryStamp { self.query = nil; self.queryID = nil } }
            do {
                struct Response: Decodable { let insight: LiveInsight? }
                let data = try await api.request("/api/mobile/insight", method: "POST", json: ["window": window,
                    "tz_offset_minutes": TimeZone.current.secondsFromGMT() / 60])
                let response = try Wire.decoder().decode(Response.self, from: data)
                try Task.checkCancellation()
                guard self.generation == stamp, self.queryID == queryStamp, let card = response.insight else { return }
                let recent = self.speech.filter { Date().timeIntervalSince($0.0) < 30 }.map(\.1).joined(separator: " ")
                guard self.budget.accept(card, now: Date(), requestedAt: now, recentSpeech: recent) else {
                    self.log.info("outcome=silent_budget_or_stale evaluated=1"); return
                }
                self.log.info("outcome=surface evaluated=1")
                self.insight = card
                self.insightAt = Date()
                self.expiry?.cancel()
                self.expiry = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(45)) } catch { return }
                    guard let self, self.generation == stamp, self.insight?.id == card.id else { return }
                    self.insight = nil; self.openedInsight = nil; self.clearNotification()
                }
                if self.alertsEnabled { await self.notify(card, stamp: stamp) }
            } catch { /* No speculative alert on timeout, offline, or malformed evidence. */ }
        }
    }

    func setAlerts(_ enabled: Bool) async {
        if !enabled { alertsEnabled = false; clearNotification(); return }
        let stamp = generation
        let accepted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        guard stamp == generation else { return }
        alertsEnabled = accepted
        if !accepted { status = "In-app insights are on. Phone notifications are disabled in Settings." }
    }

    func pause() { disconnect(); status = "Paused · live listening is off" }
    func stop() { disconnect(); alertsEnabled = false; status = "Saved · preparing the full transcript" }
    private func disconnect() {
        generation = UUID()
        worker?.cancel(); worker = nil; cancelQuery(); expiry?.cancel(); expiry = nil
        socket?.cancel(with: .goingAway, reason: nil); socket = nil
        transport?.invalidateAndCancel(); transport = nil
        speech = []; lastQuery = .distantPast; transcript = ""; insight = nil; openedInsight = nil
        clearNotification()
    }
    private func cancelQuery() { query?.cancel(); query = nil; queryID = nil }
    private func clearNotification() {
        if let id = currentNotification {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
        }
        currentNotification = nil
    }
    private func notify(_ card: LiveInsight, stamp: UUID) async {
        clearNotification()
        let id = "molterra-insight-\(stamp)"
        currentNotification = id
        let content = UNMutableNotificationContent()
        content.title = "A useful detail for this conversation"
        content.body = "Tap to see the source in Molterra."
        content.sound = .default
        // The lock screen never receives workspace quotations or names.
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        if generation != stamp { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id]) }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            if response.notification.request.identifier == self.currentNotification { self.openedInsight = self.insight }
        }
    }
}
