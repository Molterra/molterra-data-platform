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

    func testLegacyBackfillRecoversDamagedSidecarOnlyForItsOriginalOwner() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = URL(string: "https://example.test")!
        let identity = Session(accessToken: "", refreshToken: "", user: Account(id: UUID(), email: "a@example.test", fullName: nil),
                               organization: Workspace(id: UUID(), name: "A"), role: "member")
        let other = Session(accessToken: "", refreshToken: "", user: Account(id: UUID(), email: "b@example.test", fullName: nil),
                            organization: Workspace(id: UUID(), name: "B"), role: "member")
        var item = LocalRecording(id: UUID(), userId: identity.user.id, orgId: identity.organization.id, server: server.absoluteString,
                                  title: "Private call", createdAt: Date(), eventId: nil)
        item.audioExtension = "wav"
        let json = directory.appendingPathComponent("\(item.id).json")
        try Data([1, 2]).write(to: directory.appendingPathComponent(item.filename))
        try Wire.encoder().encode(item).write(to: json)
        XCTAssertEqual(try RecordingInventory.load(from: directory).first?.title, "Private call")
        try Data("bad".utf8).write(to: json)
        let recovered = try XCTUnwrap(RecordingInventory.load(from: directory).first)
        XCTAssertEqual(recovered.phase, .recovered)
        XCTAssertTrue(recovered.belongs(to: identity, server: server))
        XCTAssertFalse(recovered.belongs(to: other, server: server))
        XCTAssertEqual(recovered.filename, item.filename)
        try RecordingInventory.remove(recovered, from: directory)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    func testIdentityMismatchAndUnattributedAudioNeverBecomePlayable() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let item = LocalRecording(id: UUID(), userId: UUID(), orgId: UUID(), server: "https://a.example",
                                  title: "Private", createdAt: Date(), eventId: nil)
        try RecordingInventory.save(item, in: directory)
        let other = LocalRecording(id: item.id, userId: UUID(), orgId: UUID(), server: "https://b.example",
                                   title: "Wrong owner", createdAt: Date(), eventId: nil)
        try Wire.encoder().encode(other).write(to: directory.appendingPathComponent("\(item.id).json"))
        let wrongID = directory.appendingPathComponent("\(UUID()).json")
        try Wire.encoder().encode(item).write(to: wrongID)
        try Data([3]).write(to: directory.appendingPathComponent(item.filename))
        XCTAssertTrue(try RecordingInventory.load(from: directory).isEmpty)
        XCTAssertThrowsError(try RecordingInventory.remove(other, from: directory))
        XCTAssertThrowsError(try RecordingInventory.remove(item, from: directory))
        XCTAssertTrue(try RecordingInventory.hasUnattributedFiles(in: directory, known: []))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent(item.filename).path))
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
        let corrupt = directory.appendingPathComponent("\(UUID().uuidString).JSON")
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
