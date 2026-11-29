import XCTest
@testable import MolterraMobileCore

final class RecordingInventoryTests: XCTestCase {
    func testRemovalSucceedsWithMissingAudioOrSidecarAndCanBeRetried() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let item = LocalRecording(id: UUID(), userId: UUID(), orgId: UUID(), server: "https://example.test",
                                  title: "Recording", createdAt: Date(), eventId: nil)
        let audio = directory.appendingPathComponent(item.filename)
        let sidecar = directory.appendingPathComponent("\(item.id).json")
        let unrelated = directory.appendingPathComponent("keep.m4a")
        try Data("other recording".utf8).write(to: unrelated)
        try Data("audio".utf8).write(to: audio)
        try RecordingInventory.remove(item, from: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: audio.path))
        try Wire.encoder().encode(item).write(to: sidecar)
        try RecordingInventory.remove(item, from: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sidecar.path))
        try RecordingInventory.remove(item, from: directory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    }

    func testCorruptAndOrphanedFilesPreventCompleteCleanupClaim() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let other = LocalRecording(id: UUID(), userId: UUID(), orgId: UUID(), server: "https://other.example.com",
                                   title: "Another account", createdAt: Date(), eventId: nil)
        try Wire.encoder().encode(other).write(to: directory.appendingPathComponent("\(other.id.uuidString).json"))
        try Data("other account audio".utf8).write(to: directory.appendingPathComponent(other.filename))
        XCTAssertFalse(try RecordingInventory.hasUnattributedFiles(in: directory, known: [other]))
        let corrupt = directory.appendingPathComponent("\(UUID().uuidString).json")
        try Data("{truncated".utf8).write(to: corrupt)
        XCTAssertTrue(try RecordingInventory.hasUnattributedFiles(in: directory, known: [other]))
        try FileManager.default.removeItem(at: corrupt)
        let orphan = directory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data("orphan audio".utf8).write(to: orphan)
        XCTAssertTrue(try RecordingInventory.hasUnattributedFiles(in: directory, known: [other]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path), "Unknown ownership must not delete another account's audio.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent(other.filename).path))
    }
}
