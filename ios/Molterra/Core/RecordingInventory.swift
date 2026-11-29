import Foundation

enum RecordingInventory {
    /// Separate from the mutable sync record so a damaged sidecar never assigns
    /// the audio to whoever happens to be signed in at the next launch.
    private struct Owner: Codable {
        let id: UUID
        let userId: UUID
        let orgId: UUID
        let server: String
        let audioExtension: String
        let createdAt: Date

        init(_ item: LocalRecording) {
            id = item.id
            userId = item.userId
            orgId = item.orgId
            server = item.server
            audioExtension = item.fileExtension
            createdAt = item.createdAt
        }

        func matches(_ item: LocalRecording) -> Bool {
            id == item.id && userId == item.userId && orgId == item.orgId && server == item.server && audioExtension == item.fileExtension
        }

        var recovered: LocalRecording {
            var item = LocalRecording(id: id, userId: userId, orgId: orgId, server: server,
                                      title: "Recovered recording", createdAt: createdAt, eventId: nil)
            item.audioExtension = audioExtension
            item.phase = .recovered
            item.message = "The sync record is damaged. Listen to the local audio or remove it from this iPhone."
            return item
        }
    }

    static func write(_ data: Data, to url: URL) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    private static func ownerURL(for id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent("\(id.uuidString).owner")
    }

    private static func read(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw CocoaError(.fileReadCorruptFile) }
        return try Data(contentsOf: url)
    }

    static func readSidecar(_ url: URL, id: UUID) throws -> LocalRecording {
        let item = try Wire.decoder().decode(LocalRecording.self, from: read(url))
        guard item.id == id, url.lastPathComponent == "\(id.uuidString).json" else { throw CocoaError(.fileReadCorruptFile) }
        return item
    }

    private static func readOwner(_ url: URL, id: UUID) throws -> Owner {
        let owner = try Wire.decoder().decode(Owner.self, from: read(url))
        guard owner.id == id, AudioImportFiles.extensions.contains(owner.audioExtension) else { throw CocoaError(.fileReadCorruptFile) }
        return owner
    }

    static func ensureOwner(_ item: LocalRecording, in directory: URL) throws {
        let url = ownerURL(for: item.id, in: directory)
        if FileManager.default.fileExists(atPath: url.path) {
            guard try readOwner(url, id: item.id).matches(item) else { throw CocoaError(.fileReadCorruptFile) }
        } else {
            let sidecar = directory.appendingPathComponent("\(item.id.uuidString).json")
            if FileManager.default.fileExists(atPath: sidecar.path) {
                guard try Owner(readSidecar(sidecar, id: item.id)).matches(item) else { throw CocoaError(.fileReadCorruptFile) }
            }
            try write(Wire.encoder().encode(Owner(item)), to: url)
        }
    }

    static func save(_ item: LocalRecording, in directory: URL) throws {
        try ensureOwner(item, in: directory)
        try write(Wire.encoder().encode(item), to: directory.appendingPathComponent("\(item.id.uuidString).json"))
    }

    /// Missing or damaged metadata can be recovered only under the independent
    /// owner identity. These entries stay outside the synchronization queue.
    static func load(from directory: URL, drafts: URL? = nil) throws -> [LocalRecording] {
        let pending = try Set(drafts.map { try FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? [])
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let names = Set(files.map(\.lastPathComponent))
        let ids = Set(files.filter { $0.pathExtension == "json" || $0.pathExtension == "owner" }
            .compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
        var items: [LocalRecording] = []
        for id in ids {
            let sidecar = directory.appendingPathComponent("\(id.uuidString).json")
            let owner = ownerURL(for: id, in: directory)
            if var item = try? Wire.decoder().decode(LocalRecording.self, from: read(sidecar)) {
                guard item.id == id else { continue }
                // Backfill ownership for legacy sidecars. A conflicting or
                // unreadable existing identity must never authorize playback.
                if names.contains(owner.lastPathComponent) {
                    guard let existing = try? readOwner(owner, id: id), existing.matches(item) else { continue }
                } else {
                    // The valid sidecar still proves ownership on a full disk.
                    // Retry the additional protection on a future save or launch.
                    try? ensureOwner(item, in: directory)
                }
                // Reconciliation left this import unresolved. Its audio may
                // still be in staging or conflict with existing destination bytes.
                if pending.contains(item.filename) { continue }
                if item.imported == true, item.phase == .queued, !names.contains(item.filename) {
                    item.phase = .recovered
                    item.message = "The approved audio is unavailable. Reopen Molterra to retry recovery."
                }
                if isLocalAudio(item, in: directory, names: names) { items.append(item) }
            } else if names.contains(owner.lastPathComponent), let existing = try? readOwner(owner, id: id) {
                let item = existing.recovered
                if pending.contains(item.filename) { continue }
                if isLocalAudio(item, in: directory, names: names) { items.append(item) }
            }
        }
        return items
    }

    private static func isLocalAudio(_ item: LocalRecording, in directory: URL, names: Set<String>) -> Bool {
        // Synced recordings may legitimately have no local audio file.
        guard names.contains(item.filename) else { return true }
        let url = directory.appendingPathComponent(item.filename)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    /// Cleanup is retryable after a partial deletion. Remove the independent
    /// ownership record last, after both the audio and sync metadata are gone.
    static func remove(_ item: LocalRecording, from directory: URL) throws {
        let owner = ownerURL(for: item.id, in: directory)
        let sidecar = directory.appendingPathComponent("\(item.id.uuidString).json")
        let manager = FileManager.default
        if manager.fileExists(atPath: owner.path) {
            guard try readOwner(owner, id: item.id).matches(item) else { throw CocoaError(.fileReadCorruptFile) }
            if let stored = try? Wire.decoder().decode(LocalRecording.self, from: read(sidecar)), !Owner(stored).matches(item) {
                throw CocoaError(.fileReadCorruptFile)
            }
        } else if manager.fileExists(atPath: sidecar.path) {
            guard try Owner(readSidecar(sidecar, id: item.id)).matches(item) else { throw CocoaError(.fileReadCorruptFile) }
        }
        for name in [item.filename, sidecar.lastPathComponent, owner.lastPathComponent] {
            do { try FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { }
        }
    }

    static func hasUnattributedFiles(in directory: URL, known: [LocalRecording]) throws -> Bool {
        let recognized = Set(known.flatMap { [$0.filename, "\($0.id.uuidString).json", "\($0.id.uuidString).owner"] })
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).contains {
            let ext = $0.pathExtension.lowercased()
            return (AudioImportFiles.extensions.contains(ext) || ext == "json" || ext == "owner") && !recognized.contains($0.lastPathComponent)
        }
    }
}
