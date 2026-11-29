import Foundation

enum RecordingInventory {
    /// Cleanup is retryable after a partial deletion or automatic audio cleanup.
    /// Keep the sidecar until audio removal succeeds so failures retain ownership.
    static func remove(_ item: LocalRecording, from directory: URL) throws {
        for name in [item.filename, "\(item.id.uuidString).json"] {
            do { try FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { }
        }
    }

    /// Unknown files may belong to another account. Preserve them, but never
    /// report complete account cleanup while their ownership is uncertain.
    static func hasUnattributedFiles(in directory: URL, known: [LocalRecording]) throws -> Bool {
        let recognized = Set(known.flatMap { [$0.filename, "\($0.id.uuidString).json"] })
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .contains { (AudioImportFiles.extensions.contains($0.pathExtension.lowercased()) || $0.pathExtension == "json") && !recognized.contains($0.lastPathComponent) }
    }
}
