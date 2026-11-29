import AVFoundation
import XCTest
@testable import MolterraMobileCore

final class AudioImportTests: XCTestCase {
    private func scratch() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
    private func audio(in root: URL) throws -> URL {
        let url = root.appendingPathComponent("Apple call.WAV")
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000)!
        buffer.frameLength = 16000
        for index in 0..<16000 { buffer.floatChannelData![0][index] = Float(sin(Double(index) * 0.04) * 0.1) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }
    private func session(role: String = "member") -> Session {
        Session(accessToken: "fixture", refreshToken: "fixture", user: Account(id: UUID(), email: "member@example.test", fullName: nil),
                organization: Workspace(id: UUID(), name: "Workspace"), role: role)
    }

    func testImportedAudioKeepsExactBytesDateAndIdentityAcrossRelaunchAndDeletion() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try audio(in: root)
        let original = try Data(contentsOf: source)
        let staging = root.appendingPathComponent("drafts"), recordings = root.appendingPathComponent("recordings")
        let draft = try await AudioImportFiles.prepare(source, in: staging)
        XCTAssertEqual(try Data(contentsOf: draft.url), original)
        XCTAssertEqual(draft.duration, 1, accuracy: 0.01)
        XCTAssertEqual(draft.byteCount, Int64(original.count))
        XCTAssertEqual(draft.originalName, "Apple call.WAV")
        let identity = session(), server = URL(string: "https://api.example.test")!
        let date = Date(timeIntervalSince1970: 1700000000)
        let item = try AudioImportFiles.commit(draft, session: identity, server: server, title: "  Client follow-up  ", recordedAt: date, in: recordings)
        let reloaded = try Wire.decoder().decode(LocalRecording.self, from: Data(contentsOf: recordings.appendingPathComponent("\(item.id).json")))
        XCTAssertEqual(reloaded.title, "Client follow-up")
        XCTAssertEqual(reloaded.createdAt, date)
        XCTAssertEqual(reloaded.phase, .queued)
        XCTAssertEqual(reloaded.fileExtension, "wav")
        XCTAssertEqual(reloaded.imported, true)
        XCTAssertFalse(reloaded.needsInferredTitle)
        XCTAssertTrue(reloaded.belongs(to: identity, server: server))
        XCTAssertFalse(reloaded.belongs(to: session(), server: server))
        XCTAssertFalse(reloaded.belongs(to: identity, server: URL(string: "https://other.example.test")!))
        XCTAssertNil(reloaded.eventId, "A file name must never invent a calendar binding")
        XCTAssertEqual(try Data(contentsOf: recordings.appendingPathComponent(item.filename)), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: draft.url.path))
        try RecordingInventory.remove(reloaded, from: recordings)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: recordings.path).isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), original, "Import and removal leave the user's original untouched")
    }

    func testUnreadableEmptyOversizeRemoteAndSymlinkInputsLeaveNoDraft() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let staging = root.appendingPathComponent("drafts")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let source = try audio(in: root)
        let empty = root.appendingPathComponent("empty.m4a")
        try Data().write(to: empty)
        let fake = root.appendingPathComponent("fake.m4a")
        try Data("this is a note, not audio".utf8).write(to: fake)
        let link = root.appendingPathComponent("link.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        for (url, limit) in [(empty, AudioImportFiles.maxBytes), (fake, AudioImportFiles.maxBytes),
                             (link, AudioImportFiles.maxBytes), (source, Int64(16)),
                             (URL(string: "https://example.test/audio.m4a")!, AudioImportFiles.maxBytes)] {
            do { _ = try await AudioImportFiles.prepare(url, in: staging, limit: limit); XCTFail("Invalid import accepted") }
            catch { }
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testDraftSurvivesSourceRemovalAndRejectedConfirmation() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try audio(in: root)
        let draft = try await AudioImportFiles.prepare(source, in: root.appendingPathComponent("drafts"))
        try FileManager.default.removeItem(at: source)
        let server = URL(string: "https://api.example.test")!, directory = root.appendingPathComponent("recordings")
        XCTAssertThrowsError(try AudioImportFiles.commit(draft, session: session(role: "guest"), server: server, title: "", recordedAt: Date(), in: directory))
        XCTAssertThrowsError(try AudioImportFiles.commit(draft, session: session(), server: server, title: "", recordedAt: Date().addingTimeInterval(1000), in: directory))
        XCTAssertThrowsError(try AudioImportFiles.commit(draft, session: session(), server: server, title: String(repeating: "x", count: 181), recordedAt: Date(), in: directory))
        XCTAssertTrue(FileManager.default.fileExists(atPath: draft.url.path))
        let item = try AudioImportFiles.commit(draft, session: session(), server: server, title: "", recordedAt: Date(), in: directory)
        XCTAssertTrue(item.needsInferredTitle)
        XCTAssertEqual(item.title, "Imported conversation")
    }

    func testFailedSidecarWriteRestoresTheDraft() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let draft = try await AudioImportFiles.prepare(audio(in: root), in: root.appendingPathComponent("drafts"))
        let directory = root.appendingPathComponent("recordings")
        // A directory in place of a sidecar deterministically rejects the atomic write.
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("\(draft.id).json"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try AudioImportFiles.commit(draft, session: session(), server: URL(string: "https://api.example.test")!, title: "", recordedAt: Date(), in: directory))
        XCTAssertTrue(FileManager.default.fileExists(atPath: draft.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("\(draft.id).wav").path))
    }

    func testRelaunchFinishesConfirmedMoveAndPurgesOnlyUnconfirmedDrafts() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let drafts = root.appendingPathComponent("drafts"), recordings = root.appendingPathComponent("recordings")
        let source = try audio(in: root)
        let draft = try await AudioImportFiles.prepare(source, in: drafts)
        let abandoned = try await AudioImportFiles.prepare(source, in: drafts)
        let identity = session(), server = URL(string: "https://api.example.test")!
        let item = try AudioImportFiles.commit(draft, session: identity, server: server, title: "Call", recordedAt: Date(), in: recordings)
        let published = recordings.appendingPathComponent(item.filename)
        // Recreate process termination after durable confirmation and before
        // the move. Recovery needs no signed-in account and never retargets it.
        try FileManager.default.moveItem(at: published, to: draft.url)
        try FileManager.default.removeItem(at: recordings.appendingPathComponent("\(item.id).owner"))
        XCTAssertTrue(try RecordingInventory.load(from: recordings, drafts: drafts).isEmpty)
        try AudioImportFiles.reconcileDrafts(in: drafts, recordings: recordings)
        try AudioImportFiles.reconcileDrafts(in: drafts, recordings: recordings)
        XCTAssertEqual(try Data(contentsOf: published), try Data(contentsOf: source))
        XCTAssertFalse(FileManager.default.fileExists(atPath: abandoned.url.path))
        let reloaded = try XCTUnwrap(RecordingInventory.load(from: recordings).first)
        XCTAssertEqual(reloaded.id, item.id)
        XCTAssertTrue(reloaded.belongs(to: identity, server: server))
        XCTAssertEqual(reloaded.phase, .queued)
    }

    func testDamagedOrDuplicateConfirmationPreservesCopiesWithoutBlockingIndependentRecovery() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let drafts = root.appendingPathComponent("drafts"), recordings = root.appendingPathComponent("recordings")
        let source = try audio(in: root)
        let damaged = try await AudioImportFiles.prepare(source, in: drafts)
        let good = try await AudioImportFiles.prepare(source, in: drafts)
        let duplicate = try await AudioImportFiles.prepare(source, in: drafts)
        let identity = session(), server = URL(string: "https://api.example.test")!
        for draft in [good, duplicate] {
            let item = try AudioImportFiles.commit(draft, session: identity, server: server, title: "", recordedAt: Date(), in: recordings)
            let published = recordings.appendingPathComponent(item.filename)
            try FileManager.default.moveItem(at: published, to: draft.url)
        }
        let conflicting = recordings.appendingPathComponent(duplicate.url.lastPathComponent)
        try FileManager.default.createSymbolicLink(at: conflicting, withDestinationURL: source)
        try Data("broken".utf8).write(to: recordings.appendingPathComponent("\(damaged.id).json"))
        XCTAssertThrowsError(try AudioImportFiles.reconcileDrafts(in: drafts, recordings: recordings))
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: duplicate.url.path))
        XCTAssertTrue(try conflicting.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: good.url.path))
        let visible = try RecordingInventory.load(from: recordings, drafts: drafts)
        XCTAssertEqual(visible.map(\.id), [good.id])
        XCTAssertTrue(try RecordingInventory.hasUnattributedFiles(in: recordings, known: visible))
    }

    func testLegacySidecarsAndUntrustedExtensionsStayInsideRecordingDirectory() throws {
        var item = LocalRecording(id: UUID(), userId: UUID(), orgId: UUID(), server: "https://api.example.test",
                                  title: "In-person conversation", createdAt: Date(), eventId: nil)
        XCTAssertEqual(item.fileExtension, "m4a")
        XCTAssertTrue(item.needsInferredTitle)
        for ext in ["../../private", "/tmp/recording.wav", "json", "", "mov"] {
            item.audioExtension = ext
            XCTAssertEqual(item.filename, "\(item.id).m4a")
        }
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: root.appendingPathComponent("unknown.mp3"))
        XCTAssertTrue(try RecordingInventory.hasUnattributedFiles(in: root, known: []))
    }
}
