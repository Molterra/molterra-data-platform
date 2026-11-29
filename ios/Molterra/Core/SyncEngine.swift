import AVFoundation
import Combine
import CryptoKit
import Foundation
#if os(iOS)
import UIKit
#endif

/// The same transfer implementation is exercised by the Swift package tests.
protocol UploadTransport {
    func uploadRequest(_ path: String, method: String, json: [String: Any]?, bytes: Data?) async throws -> Data
}

extension UploadTransport {
    func request(_ path: String, method: String = "GET", json: [String: Any]? = nil, bytes: Data? = nil) async throws -> Data {
        try Task.checkCancellation()
        return try await uploadRequest(path, method: method, json: json, bytes: bytes)
    }
    func get<T: Decodable>(_ path: String) async throws -> T {
        try Wire.decoder().decode(T.self, from: await request(path))
    }
}

@MainActor
protocol RecordingSyncStore: AnyObject {
    var items: [LocalRecording] { get }
    var error: String? { get set }
    func audioURL(_ item: LocalRecording) -> URL
    func save(_ item: LocalRecording) throws
    func removeAudio(_ item: LocalRecording) throws
    func delete(_ item: LocalRecording) throws
}

@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var currentId: UUID?
    private let api: any UploadTransport
    private let store: any RecordingSyncStore
    private let server: URL
    private var transfer: Task<Bool, Never>?
    private var suspended: [UUID: Int] = [:]

    private let now: () -> Date
    private let duration: (URL) async throws -> TimeInterval

    init(api: any UploadTransport, store: any RecordingSyncStore, server: URL,
         now: @escaping () -> Date = Date.init,
         duration: @escaping (URL) async throws -> TimeInterval = { try await AVURLAsset(url: $0).load(.duration).seconds }) {
        self.api = api; self.store = store; self.server = server
        self.now = now; self.duration = duration
    }

    /// Foreground, resumable sync. iOS may suspend it after recording stops;
    /// reopening the app resumes from the server's acknowledged byte offset.
    @discardableResult
    func sync(session: Session, retry: UUID? = nil) async -> Bool {
        guard !running else { return false }
        var changed = false
        running = true
        // Finish short transfers after screen lock without pretending iOS grants
        // unbounded execution. Expiration leaves the byte ledger resumable.
        #if os(iOS)
        var background = UIBackgroundTaskIdentifier.invalid
        background = UIApplication.shared.beginBackgroundTask(withName: "Save conversation") {
            if background != .invalid { UIApplication.shared.endBackgroundTask(background); background = .invalid }
        }
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
        #endif
        defer { running = false; currentId = nil }
        let pending = store.items.filter {
            $0.workspaceDeleted != true && $0.workspaceDeletionPending != true && suspended[$0.id] == nil && $0.belongs(to: session, server: server) && ($0.phase == .queued || $0.phase == .processing || ($0.id == retry && $0.phase == .failed)
                || ($0.phase == .done && $0.confirmedUploadState != "done" && FileManager.default.fileExists(atPath: store.audioURL($0).path)))
                && ($0.id == retry || ($0.retryAfter ?? .distantPast) <= now())
        }
        for candidate in pending {
            guard !Task.isCancelled else { return changed }
            // Deletion may run while an earlier item is awaiting a response.
            // Re-read ownership and existence instead of reviving the snapshot.
            guard suspended[candidate.id] == nil,
                  let item = store.items.first(where: { $0.id == candidate.id }),
                  item.workspaceDeleted != true, item.workspaceDeletionPending != true else { continue }
            currentId = item.id
            progress = 0
            let task = Task { await self.syncItem(item, retry: retry) }
            transfer = task
            let updated = await withTaskCancellationHandler {
                await task.value
            } onCancel: { task.cancel() }
            transfer = nil
            currentId = nil
            changed = changed || updated
        }
        for item in store.items where item.workspaceDeleted != true && item.workspaceDeletionPending != true && suspended[item.id] == nil && item.phase == .done && item.confirmedUploadState == "done" && item.meetingId != nil && item.belongs(to: session, server: server) {
            do { try store.removeAudio(item) } catch { store.error = "A synced recording couldn't be removed from this iPhone. Try again." }
        }
        return changed
    }

    /// Cancel and join the writer before deleting any of its files. Only the
    /// selected recordings pause; unrelated transfers remain available.
    func withoutSync<T>(for ids: Set<UUID>, operation: () async throws -> T) async rethrows -> T {
        for id in ids { suspended[id, default: 0] += 1 }
        defer {
            for id in ids {
                if suspended[id] == 1 { suspended[id] = nil }
                else { suspended[id, default: 1] -= 1 }
            }
        }
        if let currentId, ids.contains(currentId), let transfer {
            transfer.cancel()
            _ = await transfer.value
        }
        return try await operation()
    }

    private func syncItem(_ initial: LocalRecording, retry: UUID?) async -> Bool {
        var item = initial
        let previousMeeting = item.meetingId
        let previousPhase = item.phase
        // Older builds called both done and mostly_silence successful. If
        // audio survived cleanup, verify it before authorizing deletion.
        if item.phase == .done && item.confirmedUploadState != "done" { item.phase = .processing }
        do {
            if item.uploadId == nil {
                let url = store.audioURL(item)
                let seconds = try await duration(url)
                guard seconds.isFinite, seconds > 0 else {
                    throw MobileError.message("This recording couldn't be read. Its audio remains on this iPhone.")
                }
                try Task.checkCancellation()
                let worker = Task.detached(priority: .utility) { try Self.fingerprint(url) }
                let (size, sha) = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                struct Config: Decodable { let configured: Bool; let maxBytes: Int64; let captureVersion: Int? }
                let config: Config = try await api.get("/api/uploads/config")
                guard config.configured else { throw MobileError.message("Transcription isn’t configured for your workspace yet. Your recording is saved here.") }
                guard (config.captureVersion ?? 0) >= 2 else { throw MobileError.message("This workspace needs an update before it can receive iPhone recordings. Your audio is saved here.") }
                guard size <= config.maxBytes else { throw MobileError.message("This recording exceeds the workspace upload limit.") }
                _ = try await api.request("/api/uploads/ack", method: "POST")
                struct Created: Decodable { let id: UUID?; let duplicate: Bool?; let meetingId: UUID? }
                var body: [String: Any] = ["filename": item.title.replacingOccurrences(of: "/", with: " ") + "." + item.fileExtension, "size_bytes": size,
                    "sha256": sha, "recorded_at": ISO8601DateFormatter().string(from: item.createdAt),
                    "title": item.title, "infer_title": item.needsInferredTitle]
                // Persist the invite before the backend starts understanding,
                // so calendar attendees participate in its first graph pass.
                if let eventId = item.eventId { body["event_id"] = eventId.uuidString }
                let data = try await api.request("/api/uploads", method: "POST", json: body)
                let created = try Wire.decoder().decode(Created.self, from: data)
                if created.duplicate == true {
                    // Follow the existing upload ledger to terminal status;
                    // do not rename a duplicate shared by a colleague.
                    item.meetingId = created.meetingId
                    item.attached = true
                }
                guard let id = created.id else { throw MobileError.message("The server didn't create an upload.") }
                item.uploadId = id
                item.attached = item.attached || item.eventId != nil
                item.duration = seconds
                try store.save(item) // durable before the first byte leaves
            }
            guard let id = item.uploadId else { return false }
            var status: UploadStatus = try await api.get("/api/uploads/\(id)")
            // A lost server spool can be rebuilt from the retained local file.
            // Bound automatic recoveries so unhealthy storage cannot loop uploads.
            let recoverSpool = status.state == "failed_unreadable" && (item.spoolRecoveries ?? 0) < 2
                && FileManager.default.fileExists(atPath: store.audioURL(item).path)
            if status.failed && (item.id == retry || recoverSpool) {
                if status.state == "failed_unreadable" {
                    item.spoolRecoveries = (item.spoolRecoveries ?? 0) + 1
                    try store.save(item) // persist the recovery budget before retrying
                }
                status = try Wire.decoder().decode(UploadStatus.self, from: await api.request("/api/uploads/\(id)/retry", method: "POST"))
            }
            if status.state == "uploading" {
                try await sendFile(item, offset: status.receivedBytes)
                _ = try await api.request("/api/uploads/\(id)/complete", method: "POST")
                status = try await api.get("/api/uploads/\(id)")
            }
            item.phase = .processing
            item.message = status.label
            item.confirmedUploadState = status.state
            item.meetingId = status.meetingId
            if item.needsInferredTitle, let inferred = status.meetingTitle, !inferred.isEmpty {
                item.title = inferred
                // This name came from the server's understanding pass;
                // it is not a user rename to send back via /attach.
                item.attached = true
            }
            if status.state == "mostly_silence" {
                throw MobileError.message("No speech was transcribed. Your audio is still on this iPhone; listen to it before removing it.")
            }
            if status.state == "done" && status.meetingId == nil {
                throw MobileError.message("The server has not confirmed a saved meeting. Your audio is still on this iPhone. Retry sync to check again.")
            }
            if status.failed {
                item.phase = .failed
                item.message = status.error ?? "Processing paused. Tap “Retry sync” to try again."
            }
            // Attachment can only happen after the transcript exists. It is
            // retried after relaunch; no second meeting is created by the app.
            if status.meetingId != nil && !item.attached && !item.needsInferredTitle {
                var body: [String: Any] = ["title": item.title]
                if let eventId = item.eventId { body = ["event_id": eventId.uuidString] }
                _ = try await api.request("/api/uploads/\(id)/attach", method: "POST", json: body)
                item.attached = true
            }
            item.retryCount = nil
            item.retryAfter = nil
            if status.finished {
                // Save terminal state first; if deletion fails, the next
                // cleanup retries it. Never remove the only copy on upload ACK.
                item.phase = .done
                try store.save(item)
                try store.removeAudio(item)
            }
            try store.save(item)
        } catch {
            // An offline phone retries automatically on the next foreground
            // sync. Provider/data errors remain explicit, user-retriable failures.
            // Cleanup failure must never turn an acknowledged recording back
            // into an upload; the cleanup pass below can retry independently.
            if item.phase != .done {
                let transient = Self.isRetryable(error)
                item.phase = transient ? .queued : .failed
                if transient {
                    let failures = min((item.retryCount ?? 0) + 1, 7)
                    item.retryCount = failures
                    item.retryAfter = now().addingTimeInterval(min(300, 8 * pow(2, Double(failures - 1))))
                }
                item.message = transient ? "Sync paused. Your audio is saved here and will retry automatically while Molterra is open." : error.localizedDescription
            } else { store.error = error.localizedDescription }
            do { try store.save(item) } catch { store.error = error.localizedDescription }
        }
        return previousMeeting != item.meetingId || previousPhase != item.phase
    }

    private static func isRetryable(_ error: Error) -> Bool {
        if error is URLError || error is CancellationError { return true }
        if case MobileError.http(let status, _) = error {
            return [408, 425, 429].contains(status) || (500...599).contains(status)
        }
        return false
    }

    private func sendFile(_ item: LocalRecording, offset: Int64) async throws {
        guard let id = item.uploadId else { return }
        let url = store.audioURL(item)
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64 ?? 0
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var position = try UploadOffset.validate(offset, size: size)
        var stalls = 0
        while position < size {
            try Task.checkCancellation()
            try handle.seek(toOffset: UInt64(position))
            guard let bytes = try handle.read(upToCount: 2 * 1024 * 1024), !bytes.isEmpty else { throw MobileError.message("Couldn't read the next audio chunk.") }
            struct Ack: Decodable { let receivedBytes: Int64 }
            let ack = try Wire.decoder().decode(Ack.self, from: await api.request("/api/uploads/\(id)/chunk?offset=\(position)", method: "PUT", bytes: bytes))
            let next = try UploadOffset.validate(ack.receivedBytes, size: size)
            stalls = next <= position ? stalls + 1 : 0
            guard stalls < 3 else { throw MobileError.http(503, "Upload paused while the server recovers.") }
            position = next
            progress = Double(position) / Double(size)
        }
    }

    nonisolated private static func fingerprint(_ url: URL) throws -> (Int64, String) {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var size: Int64 = 0
        while true {
            try Task.checkCancellation()
            guard let chunk = try file.read(upToCount: 1024 * 1024), !chunk.isEmpty else { break }
            hash.update(data: chunk); size += Int64(chunk.count)
        }
        return (size, hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
}
