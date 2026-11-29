import Foundation

@MainActor
struct RecordingDeletion {
    let api: any UploadTransport
    let store: any RecordingSyncStore
    let sync: SyncEngine
    let server: URL

    func removeLocal(_ id: UUID, session: Session) async throws {
        guard let item = store.items.first(where: { $0.id == id }) else { return }
        guard item.belongs(to: session, server: server) else {
            throw MobileError.message("This recording belongs to a different account or workspace.")
        }
        try await sync.withoutSync(for: [id]) {
            try store.delete(item)
        }
    }

    /// Uses the same reversible meeting deletion as the web product. Existing
    /// tasks and derived company memory are not erased by this endpoint.
    /// A returned warning means server deletion succeeded but local cleanup did not.
    func deleteMeeting(_ id: UUID, session: Session) async throws -> String? {
        guard ["owner", "admin", "member"].contains(session.role) else {
            throw MobileError.message("Deleting a meeting requires a member account in this workspace.")
        }
        // The server can publish a meeting before a status poll persists its
        // local link. Join those writers, then resolve their upload ledgers.
        let candidates = Set(store.items.filter {
            $0.belongs(to: session, server: server) && ($0.meetingId == id || ($0.meetingId == nil && $0.phase != .recording))
        }.map(\.id))
        return try await sync.withoutSync(for: candidates) {
            var related: [LocalRecording] = []
            for var item in store.items where candidates.contains(item.id) {
                if item.meetingId == nil, let uploadId = item.uploadId {
                    do {
                        let status: UploadStatus = try await api.get("/api/uploads/\(uploadId)")
                        item.meetingId = status.meetingId
                    } catch MobileError.http(404, _) {
                        // An expired ledger cannot identify this recording as
                        // related. Preserve it without blocking another deletion.
                    }
                }
                if item.meetingId == id { related.append(item) }
            }
            // Commit the intent BEFORE the remote mutation. If storage cannot
            // save it, do not delete remotely. Ambiguous network failures retain
            // this marker across relaunch; retrying DELETE is idempotent.
            for var item in related {
                item.workspaceDeletionPending = true
                item.message = "Workspace deletion is pending. Tap “Delete meeting” to try again."
                try store.save(item)
            }
            // Keep every local copy if the server refuses or cannot confirm deletion.
            _ = try await api.request("/api/notes/call/\(id)", method: "DELETE")
            var cleanupFailed = false
            for var item in related {
                item.workspaceDeletionPending = true
                item.workspaceDeleted = true
                item.message = "Deleted from your workspace. Remove the remaining copy from this iPhone."
                // A full disk may reject the recovery marker while still
                // allowing file removal. Always attempt the requested cleanup.
                try? store.save(item)
                do { try store.delete(item) } catch { cleanupFailed = true }
            }
            return cleanupFailed ? "The meeting was deleted from your workspace. A local copy could not be removed; open it under From your iPhone and try “Remove from this iPhone” again." : nil
        }
    }
}
