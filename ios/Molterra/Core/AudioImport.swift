import AVFoundation
import Foundation

/// Unconfirmed audio stays local and has no upload identity. The user chooses
/// the destination account explicitly before it enters RecordingStore.
struct AudioImportDraft: Identifiable {
    let id: UUID
    let url: URL
    let originalName: String
    let duration: TimeInterval
    let byteCount: Int64
}

enum AudioImportFiles {
    static let extensions: Set<String> = ["m4a", "mp3", "wav", "aac", "flac"]
    static let maxBytes: Int64 = 1024 * 1024 * 1024

    static func prepare(_ source: URL, in directory: URL, limit: Int64 = maxBytes) async throws -> AudioImportDraft {
        guard source.isFileURL, extensions.contains(source.pathExtension.lowercased()) else {
            throw MobileError.message("Choose an M4A, MP3, WAV, AAC or FLAC audio file. In Notes, export the recording’s audio rather than the note or transcript.")
        }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let worker = Task.detached(priority: .userInitiated) {
            let id = UUID()
            let destination = directory.appendingPathComponent(id.uuidString).appendingPathExtension(source.pathExtension.lowercased())
            do {
                try protectedDirectory(directory)
                let bytes = try coordinatedCopy(source, to: destination, limit: limit)
                let asset = AVURLAsset(url: destination)
                let tracks = try await asset.loadTracks(withMediaType: .audio)
                let seconds = try await asset.load(.duration).seconds
                try Task.checkCancellation()
                guard !tracks.isEmpty, seconds.isFinite, seconds > 0 else {
                    throw MobileError.message("This file has no readable audio. Export the original recording from Notes and try again.")
                }
                return AudioImportDraft(id: id, url: destination, originalName: source.lastPathComponent,
                                        duration: seconds, byteCount: bytes)
            } catch {
                try? FileManager.default.removeItem(at: destination)
                throw error
            }
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }

    /// Retain the exact source bytes for upload fingerprinting and server-side
    /// deduplication. File-provider URLs are borrowed only for this copy.
    private static func coordinatedCopy(_ source: URL, to destination: URL, limit: Int64) throws -> Int64 {
        var coordinationError: NSError?
        var result: Result<Int64, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            result = Result {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true else {
                    throw MobileError.message("Choose an audio file, rather than a folder or link.")
                }
                guard let size = values.fileSize, size > 0, Int64(size) <= limit else {
                    throw MobileError.message("Choose a nonempty recording up to 1 GB. You can trim a larger recording before importing it.")
                }
                guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try protect(destination)
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                let output = try FileHandle(forWritingTo: destination)
                defer { try? output.close() }
                var bytes: Int64 = 0
                while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                    try Task.checkCancellation()
                    bytes += Int64(chunk.count)
                    guard bytes <= limit else { throw MobileError.message("This recording exceeds the 1 GB import limit.") }
                    try output.write(contentsOf: chunk)
                }
                guard bytes > 0 else { throw MobileError.message("This recording is empty.") }
                try output.synchronize()
                return bytes
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    /// No async boundary between account confirmation and durable ownership.
    /// Failed sidecar writes leave the draft in place; the original external file is
    /// never moved or deleted by this module.
    static func commit(_ draft: AudioImportDraft, session: Session, server: URL,
                       title: String, recordedAt: Date, in directory: URL,
                       now: Date = Date()) throws -> LocalRecording {
        guard ["owner", "admin", "member"].contains(session.role) else {
            throw MobileError.message("Importing requires a member account in this workspace.")
        }
        guard recordedAt <= now, recordedAt.timeIntervalSince1970.isFinite else {
            throw MobileError.message("Choose the date and time when this conversation happened.")
        }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count <= 180, !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw MobileError.message("Use a title of up to 180 characters on one line.")
        }
        var item = LocalRecording(id: draft.id, userId: session.user.id, orgId: session.organization.id,
                                  server: server.absoluteString, title: name.isEmpty ? "Imported conversation" : name,
                                  createdAt: recordedAt, eventId: nil)
        item.audioExtension = draft.url.pathExtension.lowercased()
        item.inferTitle = name.isEmpty
        item.imported = true
        item.duration = draft.duration
        item.phase = .queued
        item.message = "Ready to sync"
        try protectedDirectory(directory)
        let destination = directory.appendingPathComponent(item.filename)
        let sidecar = directory.appendingPathComponent("\(item.id.uuidString).json")
        guard draft.url.lastPathComponent == item.filename,
              !FileManager.default.fileExists(atPath: destination.path),
              !FileManager.default.fileExists(atPath: sidecar.path),
              !FileManager.default.fileExists(atPath: directory.appendingPathComponent("\(item.id.uuidString).owner").path)
        else { throw MobileError.message("This import conflicts with an existing recording. Reopen Molterra before trying again.") }

        // The sidecar is the durable confirmation. It contains the immutable
        // account, source basename, call details and queued state before audio
        // moves. A launch between these writes finishes the same move.
        do {
            try RecordingInventory.write(Wire.encoder().encode(item), to: sidecar)
            try RecordingInventory.ensureOwner(item, in: directory)
            try FileManager.default.moveItem(at: draft.url, to: destination)
        } catch {
            // These two names were reserved by this confirmation. The draft and
            // any unexpected destination audio are never removed on rollback.
            for url in [sidecar, directory.appendingPathComponent("\(item.id.uuidString).owner")] {
                do { try FileManager.default.removeItem(at: url) }
                catch let error as CocoaError where error.code == .fileNoSuchFile { }
            }
            throw error
        }
        return item
    }

    /// Reconcile before purging unconfirmed drafts. Read errors keep the draft
    /// in place so an inaccessible or damaged confirmation cannot lose audio.
    static func reconcileDrafts(in drafts: URL, recordings: URL) throws {
        try protectedDirectory(drafts)
        try protectedDirectory(recordings)
        let files = try FileManager.default.contentsOfDirectory(at: drafts, includingPropertiesForKeys: nil)
        let recordingNames = Set(try FileManager.default.contentsOfDirectory(atPath: recordings.path))
        var failure: Error?
        for file in files {
            do {
                let basename = file.deletingPathExtension().lastPathComponent
                guard let id = UUID(uuidString: basename), recordingNames.contains("\(id.uuidString).json") else {
                    try FileManager.default.removeItem(at: file)
                    continue
                }
                let sidecar = recordings.appendingPathComponent("\(id.uuidString).json")
                let item = try RecordingInventory.readSidecar(sidecar, id: id)
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard item.imported == true, item.phase == .queued, item.uploadId == nil, item.filename == file.lastPathComponent,
                      values.isRegularFile == true, values.isSymbolicLink != true, !recordingNames.contains(item.filename)
                else { throw CocoaError(.fileReadCorruptFile) }
                try RecordingInventory.ensureOwner(item, in: recordings)
                try FileManager.default.moveItem(at: file, to: recordings.appendingPathComponent(item.filename))
            } catch {
                // Keep every ambiguous/unreadable copy and finish independent
                // confirmations before reporting a cleanup failure.
                failure = error
            }
        }
        if let failure { throw failure }
    }

    static func protectedDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try protect(directory)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private static func protect(_ url: URL) throws {
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
    }
}
