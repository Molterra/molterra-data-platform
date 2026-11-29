import XCTest
@testable import MolterraMobileCore

/// Exercises the production sync engine with real files and serialized sidecars.
/// The transport injects server/network faults without calling paid ASR models.
@MainActor
final class SyncTests: XCTestCase {
    private let server = URL(string: "https://sync.example.test")!
    private func session() -> Session {
        Session(accessToken: "fixture", refreshToken: "fixture", user: Account(id: UUID(), email: "user@example.test", fullName: nil),
                organization: Workspace(id: UUID(), name: "Test"), role: "member")
    }
    private func recording(_ session: Session) -> LocalRecording {
        var item = LocalRecording(id: UUID(), userId: session.user.id, orgId: session.organization.id,
                                  server: server.absoluteString, title: "In-person conversation", createdAt: Date(), eventId: nil)
        item.phase = .queued
        return item
    }

    func testImportedWavePreservesDateAndBytesThroughOfflineRetryAndUsesInferredTitle() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity)
        item.audioExtension = "wav"; item.imported = true; item.inferTitle = true
        item.title = "Imported conversation"
        let bytes = Data("unaltered imported WAV audio".utf8)
        try store.add(item, audio: bytes)
        api.loseChunkResponse = true
        let engine = SyncEngine(api: api, store: store, server: server, duration: { _ in 3 })
        await engine.sync(session: session())
        XCTAssertEqual(api.requests, 0, "A queued import cannot follow a different account")
        await engine.sync(session: identity)
        XCTAssertTrue(store.hasAudio(item))
        try store.reload()
        XCTAssertEqual(store.items[0].audioExtension, "wav")
        XCTAssertEqual(api.createBody?["filename"] as? String, "Imported conversation.wav")
        XCTAssertEqual(api.createBody?["recorded_at"] as? String, ISO8601DateFormatter().string(from: item.createdAt))
        XCTAssertNil(api.createBody?["event_id"])
        XCTAssertEqual(api.createBody?["title"] as? String, "Imported conversation")
        XCTAssertEqual(api.createBody?["infer_title"] as? Bool, true)
        api.meetingTitle = "Client call about the pilot"
        await engine.sync(session: identity, retry: item.id)
        XCTAssertEqual(api.audio, bytes)
        XCTAssertEqual(api.creates, 1)
        XCTAssertEqual(store.items[0].title, "Client call about the pilot")
        XCTAssertFalse(api.requestLog.contains { $0.0.hasSuffix("/attach") }, "A generated title is not a user edit")
        XCTAssertTrue(store.hasAudio(item))
        api.state = "done"
        await engine.sync(session: identity)
        XCTAssertEqual(store.items[0].meetingId, api.meeting)
        XCTAssertFalse(store.hasAudio(item))
    }

    func testTransferCancelledBeforeFingerprintDoesNotTurnAnUnavailableFileIntoAFailure() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        let item = recording(identity)
        try store.add(item)
        try store.removeAudio(item)
        let engine = SyncEngine(api: api, store: store, server: server, duration: { _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return 3
        })

        await engine.sync(session: identity)

        XCTAssertTrue(api.requestLog.isEmpty)
        XCTAssertEqual(store.items.first?.phase, .queued)
    }

    func testOlderBackendRetainsAudioWithoutUploadingUnsupportedTitleIntent() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        let item = recording(identity)
        try store.add(item)
        api.captureVersion = 1
        let engine = SyncEngine(api: api, store: store, server: server, duration: { _ in 3 })
        await engine.sync(session: identity)
        XCTAssertEqual(api.creates, 0)
        XCTAssertTrue(store.hasAudio(item))
        XCTAssertEqual(store.items[0].phase, .failed)
        api.captureVersion = 2
        await engine.sync(session: identity, retry: item.id)
        XCTAssertEqual(api.creates, 1)
    }

    func testExplicitPlaceholderTitleIsSentWithoutInference() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity)
        item.inferTitle = false
        try store.add(item)
        let engine = SyncEngine(api: api, store: store, server: server, duration: { _ in 3 })
        await engine.sync(session: identity)
        XCTAssertEqual(api.createBody?["title"] as? String, "In-person conversation")
        XCTAssertEqual(api.createBody?["infer_title"] as? Bool, false)
        XCTAssertTrue(api.requestLog.contains { $0.0.hasSuffix("/attach") })
    }

    func testDuplicateImportFollowsExistingMeetingWithoutUploadingOrRenamingIt() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity)
        item.audioExtension = "mp3"; item.imported = true; item.inferTitle = false
        item.title = "A different local title"
        try store.add(item)
        api.duplicate = true; api.state = "done"
        let engine = SyncEngine(api: api, store: store, server: server, duration: { _ in 3 })
        await engine.sync(session: identity)
        XCTAssertEqual(store.items[0].meetingId, api.meeting)
        XCTAssertEqual(store.items[0].phase, .done)
        XCTAssertEqual(api.completes, 0)
        XCTAssertTrue(api.audio.isEmpty)
        XCTAssertFalse(api.requestLog.contains { $0.0.hasSuffix("/attach") })
    }

    func testLostChunkAcknowledgementAndRelaunchResumeEveryByteWithoutDuplicateMeeting() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        let item = recording(identity)
        let audio = Data((0..<(2 * 1024 * 1024 + 71)).map { UInt8($0 % 251) })
        try store.add(item, audio: audio)
        api.loseChunkResponse = true
        let first = SyncEngine(api: api, store: store, server: server, duration: { _ in 42 })
        await first.sync(session: identity)
        XCTAssertEqual(store.items[0].phase, .queued)
        XCTAssertEqual(api.audio.count, 2 * 1024 * 1024, "server accepted bytes before response was lost")
        XCTAssertNotNil(store.items[0].uploadId)
        XCTAssertTrue(store.hasAudio(item))

        // Relaunch reconstructs from disk. Explicit retry overrides the persisted backoff.
        try store.reload()
        let second = SyncEngine(api: api, store: store, server: server, duration: { _ in 42 })
        await second.sync(session: identity, retry: item.id)
        XCTAssertEqual(api.audio, audio)
        XCTAssertEqual(api.creates, 1)
        XCTAssertEqual(api.completes, 1)
        XCTAssertEqual(store.items[0].phase, .processing)
        XCTAssertTrue(store.hasAudio(item), "upload acceptance alone cannot delete audio")
        api.state = "done"
        await second.sync(session: identity)
        XCTAssertEqual(store.items[0].phase, .done)
        XCTAssertEqual(store.items[0].meetingId, api.meeting)
        XCTAssertFalse(store.hasAudio(item))
    }

    func testTemporaryHTTPFailuresBackOffAcrossRelaunchThenResume() async throws {
        for code in [408, 425, 429, 500, 502, 503, 504] {
            let identity = session(), store = try DiskQueue(), api = UploadServer()
            defer { store.cleanup() }
            let item = recording(identity)
            try store.add(item)
            var clock = Date(timeIntervalSince1970: 1_000)
            api.nextError = MobileError.http(code, "Temporary failure")
            let first = SyncEngine(api: api, store: store, server: server, now: { clock }, duration: { _ in 1 })
            await first.sync(session: identity)
            XCTAssertEqual(store.items[0].phase, .queued, "HTTP \(code)")
            XCTAssertEqual(store.items[0].retryCount, 1)
            try store.reload()
            let second = SyncEngine(api: api, store: store, server: server, now: { clock }, duration: { _ in 1 })
            let requests = api.requests
            await second.sync(session: identity)
            XCTAssertEqual(api.requests, requests, "backoff survives restart")
            clock = clock.addingTimeInterval(9)
            await second.sync(session: identity)
            XCTAssertEqual(store.items[0].phase, .processing)
            XCTAssertNil(store.items[0].retryAfter)
            XCTAssertTrue(store.hasAudio(item))
        }
    }

    func testPermanentFailureStaysVisibleAndKeepsAudio() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        let item = recording(identity)
        try store.add(item)
        api.nextError = MobileError.http(403, "Workspace access revoked")
        let engine = SyncEngine(api: api, store: store, server: server, duration: { _ in 1 })
        await engine.sync(session: identity)
        let count = api.requests
        await engine.sync(session: identity)
        XCTAssertEqual(api.requests, count)
        XCTAssertEqual(store.items[0].phase, .failed)
        XCTAssertTrue(store.hasAudio(item))
    }

    func testNoSpeechOrUnconfirmedMeetingNeverDeletesAudio() async throws {
        for state in ["mostly_silence", "done"] {
            let identity = session(), store = try DiskQueue(), api = UploadServer()
            defer { store.cleanup() }
            var item = recording(identity)
            item.uploadId = api.id; item.phase = .processing
            try store.add(item)
            api.state = state; api.omitMeeting = state == "done"
            let engine = SyncEngine(api: api, store: store, server: server)
            await engine.sync(session: identity)
            XCTAssertEqual(store.items[0].phase, .failed)
            XCTAssertTrue(store.hasAudio(item))
        }
    }

    func testLostServerSpoolAutomaticallyResendsLocalAudioWithBoundedRecovery() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity)
        item.uploadId = api.id; item.phase = .processing
        let bytes = Data("a recording retained on the phone".utf8)
        try store.add(item, audio: bytes)
        let engine = SyncEngine(api: api, store: store, server: server)
        for _ in 0..<2 {
            api.state = "failed_unreadable"; api.audio = Data()
            await engine.sync(session: identity)
            XCTAssertEqual(api.audio, bytes)
            XCTAssertEqual(store.items[0].phase, .processing)
        }
        try store.reload()
        api.state = "failed_unreadable"
        await engine.sync(session: identity)
        XCTAssertEqual(api.retries, 2)
        XCTAssertEqual(store.items[0].phase, .failed)
        XCTAssertTrue(store.hasAudio(item))
    }

    func testForeignRecordingsNeverUploadOrGetCleanedUp() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        let foreign = recording(session())
        var otherServer = recording(identity)
        otherServer = LocalRecording(id: otherServer.id, userId: identity.user.id, orgId: identity.organization.id,
                                     server: "https://another.example.test", title: "Elsewhere", createdAt: Date(), eventId: nil, phase: .done, meetingId: UUID())
        try store.add(foreign); try store.add(otherServer)
        let engine = SyncEngine(api: api, store: store, server: server)
        await engine.sync(session: identity, retry: foreign.id)
        XCTAssertEqual(api.requests, 0)
        XCTAssertTrue(store.hasAudio(foreign))
        XCTAssertTrue(store.hasAudio(otherServer))
    }

    func testCleanupFailureDoesNotReuploadAcknowledgedRecording() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity)
        item.uploadId = api.id; item.phase = .processing
        try store.add(item)
        api.state = "done"; store.failRemoval = true
        let engine = SyncEngine(api: api, store: store, server: server)
        await engine.sync(session: identity)
        XCTAssertEqual(store.items[0].phase, .done)
        XCTAssertTrue(store.hasAudio(item))
        let count = api.requests
        store.failRemoval = false
        await engine.sync(session: identity)
        XCTAssertEqual(api.requests, count)
        XCTAssertFalse(store.hasAudio(item))
    }

    func testLegacyDoneSidecarRechecksServerBeforeResidualAudioCleanup() async throws {
        for state in ["done", "mostly_silence"] {
            let identity = session(), store = try DiskQueue(), api = UploadServer()
            defer { store.cleanup() }
            var item = recording(identity)
            item.uploadId = api.id; item.meetingId = api.meeting; item.phase = .done
            try store.add(item)
            try store.reload()
            XCTAssertNil(store.items[0].confirmedUploadState)
            api.state = state
            api.nextError = URLError(.notConnectedToInternet)
            let engine = SyncEngine(api: api, store: store, server: server)
            await engine.sync(session: identity)
            XCTAssertTrue(store.hasAudio(item), "offline migration cannot infer a successful transcript")
            await engine.sync(session: identity, retry: item.id)
            XCTAssertEqual(store.hasAudio(item), state == "mostly_silence")
            XCTAssertEqual(store.items[0].phase, state == "done" ? .done : .failed)
        }
    }

    func testOldSidecarsDecodeAndSaveFailureCannotDeleteAudio() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity)
        item.uploadId = api.id; item.phase = .processing
        try store.add(item)
        // Optional retry fields are absent in older app versions.
        let data = try Wire.encoder().encode(item)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("retry_after"))
        XCTAssertNil(try Wire.decoder().decode(LocalRecording.self, from: data).retryAfter)
        api.state = "done"; store.failSave = true
        let engine = SyncEngine(api: api, store: store, server: server)
        await engine.sync(session: identity)
        XCTAssertTrue(store.hasAudio(item))
        XCTAssertEqual(store.items[0].phase, .processing)
        store.failSave = false
        await engine.sync(session: identity)
        XCTAssertFalse(store.hasAudio(item))
    }
}

@MainActor
extension SyncTests {
    func testExpiredUnlinkedUploadDoesNotBlockDeletingAnotherMeeting() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity); item.uploadId = api.id
        try store.add(item); api.nextError = MobileError.http(404, "Upload expired")
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        _ = try await deletion.deleteMeeting(api.meeting, session: identity)
        XCTAssertEqual(api.requestLog.last?.1, "DELETE")
        XCTAssertTrue(store.hasAudio(item))
        XCTAssertNil(store.items[0].workspaceDeletionPending)
    }

    func testDeletionIntentSurvivesStorageFailureAfterRemoteSuccessAndRelaunch() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity); item.meetingId = api.meeting
        try store.add(item)
        api.onDelete = { store.failSave = true; store.failRemoval = true }
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        let warning = try await deletion.deleteMeeting(api.meeting, session: identity)
        XCTAssertNotNil(warning)
        let calls = api.requests
        try store.reload()
        XCTAssertEqual(store.items[0].workspaceDeletionPending, true)
        await SyncEngine(api: api, store: store, server: server).sync(session: identity, retry: item.id)
        XCTAssertEqual(api.requests, calls)
        XCTAssertTrue(store.hasAudio(item), "Storage failure must be reported, not hidden.")
    }

    func testWorkspaceDeletionDoesNotRunWithoutDurableIntentButLocalRemovalStillFreesSpace() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity); item.meetingId = api.meeting
        try store.add(item); store.failSave = true
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        do {
            _ = try await deletion.deleteMeeting(api.meeting, session: identity)
            XCTFail("Do not mutate the server without a durable local intent.")
        } catch { }
        XCTAssertEqual(api.requests, 0)
        XCTAssertTrue(store.hasAudio(item))
        try await deletion.removeLocal(item.id, session: identity)
        XCTAssertFalse(store.hasAudio(item))
        try store.reload()
        XCTAssertTrue(store.items.isEmpty)
    }

    func testDeletionResolvesAnUnlinkedRecordingWhileItsStatusPollIsInFlight() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity); item.phase = .processing; item.uploadId = api.id
        try store.add(item)
        api.state = "understanding"
        let entered = XCTestExpectation(description: "Status poll in flight")
        api.pauseNextStatus = entered
        let engine = SyncEngine(api: api, store: store, server: server)
        let transfer = Task { await engine.sync(session: identity) }
        await fulfillment(of: [entered], timeout: 3)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        let warning = try await deletion.deleteMeeting(api.meeting, session: identity)
        _ = await transfer.value
        XCTAssertNil(warning)
        XCTAssertTrue(api.statusCancelled)
        XCTAssertEqual(api.requestLog.last?.1, "DELETE")
        try store.reload()
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.hasAudio(item))
    }

    func testResolvingAnUnlinkedUploadNeverDeletesAnUnrelatedMeetingRecording() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity); item.phase = .processing; item.uploadId = api.id
        try store.add(item); api.state = "understanding"
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        _ = try await deletion.deleteMeeting(UUID(), session: identity)
        try store.reload()
        XCTAssertEqual(store.items.map(\.id), [item.id])
        XCTAssertNil(store.items[0].workspaceDeletionPending)
        XCTAssertTrue(store.hasAudio(item))
    }

    func testReadOnlyMemberCannotDeleteWorkspaceMeeting() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        let reader = Session(accessToken: identity.accessToken, refreshToken: identity.refreshToken,
            user: identity.user, organization: identity.organization, role: "viewer")
        var item = recording(identity); item.meetingId = api.meeting
        try store.add(item)
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        do {
            _ = try await deletion.deleteMeeting(api.meeting, session: reader)
            XCTFail("Read-only accounts must not submit a deletion.")
        } catch { }
        XCTAssertEqual(api.requests, 0)
        XCTAssertTrue(store.hasAudio(item))
    }

    func testRemovingAnUploadingRecordingCancelsAndJoinsItsWriter() async throws {
        let identity = session(), store = try DiskQueue(), api = SuspendedUpload()
        defer { store.cleanup() }
        var item = recording(identity)
        item.uploadId = UUID(); item.phase = .processing
        try store.add(item)
        let engine = SyncEngine(api: api, store: store, server: server)
        let transfer = Task { await engine.sync(session: identity) }
        await fulfillment(of: [api.entered], timeout: 3)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        try await deletion.removeLocal(item.id, session: identity)
        _ = await transfer.value
        XCTAssertTrue(api.cancelled)
        XCTAssertFalse(store.hasAudio(item))
        try store.reload()
        XCTAssertTrue(store.items.isEmpty, "The cancelled writer must not recreate its sidecar.")
        let calls = api.calls
        await engine.sync(session: identity)
        XCTAssertEqual(api.calls, calls)
    }

    func testRemovingQueuedRecordingDoesNotCancelAnotherUploadOrRevivePendingSnapshot() async throws {
        let identity = session(), store = try DiskQueue(), api = SuspendedUpload()
        defer { store.cleanup() }
        var first = recording(identity)
        first.uploadId = UUID(); first.phase = .processing
        let second = recording(identity)
        try store.add(first); try store.add(second)
        let engine = SyncEngine(api: api, store: store, server: server)
        let transfer = Task { await engine.sync(session: identity) }
        await fulfillment(of: [api.entered], timeout: 3)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        try await deletion.removeLocal(second.id, session: identity)
        XCTAssertFalse(api.cancelled, "An unrelated upload should keep running.")
        XCTAssertTrue(store.hasAudio(first))
        api.release()
        _ = await transfer.value
        try store.reload()
        XCTAssertFalse(store.items.contains { $0.id == second.id })
        XCTAssertFalse(store.hasAudio(second))
        XCTAssertEqual(api.calls, 1, "The old pending snapshot must not upload the removed item.")
    }

    func testWorkspaceDeletionUsesTheWebEndpointAndPreservesOtherAccounts() async throws {
        let identity = session(), other = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity), foreign = recording(other)
        item.meetingId = api.meeting; foreign.meetingId = api.meeting
        try store.add(item); try store.add(foreign)
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        let warning = try await deletion.deleteMeeting(api.meeting, session: identity)
        XCTAssertNil(warning)
        XCTAssertEqual(api.requestLog.last?.0, "/api/notes/call/\(api.meeting)")
        XCTAssertEqual(api.requestLog.last?.1, "DELETE")
        try store.reload()
        XCTAssertEqual(store.items.map(\.id), [foreign.id])
        XCTAssertTrue(store.hasAudio(foreign))
        do {
            try await deletion.removeLocal(foreign.id, session: identity)
            XCTFail("Another account's audio must remain inaccessible.")
        } catch { }
        XCTAssertTrue(store.hasAudio(foreign))
    }

    func testRejectedWorkspaceDeletionRetainsAudioAndSidecar() async throws {
        for failure in [MobileError.http(403, "Not allowed"), MobileError.http(503, "Offline")] {
            let identity = session(), store = try DiskQueue(), api = UploadServer()
            defer { store.cleanup() }
            var item = recording(identity); item.meetingId = api.meeting
            try store.add(item); api.nextError = failure
            let engine = SyncEngine(api: api, store: store, server: server)
            let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
            do {
                _ = try await deletion.deleteMeeting(api.meeting, session: identity)
                XCTFail("Deletion must not report success without server confirmation.")
            } catch { }
            try store.reload()
            XCTAssertEqual(store.items.count, 1)
            XCTAssertNil(store.items[0].workspaceDeleted)
            XCTAssertEqual(store.items[0].workspaceDeletionPending, true)
            XCTAssertTrue(store.hasAudio(item))
            let calls = api.requests
            await SyncEngine(api: api, store: store, server: server).sync(session: identity, retry: item.id)
            XCTAssertEqual(api.requests, calls, "An uncertain DELETE must not revive an upload after relaunch.")
            _ = try await deletion.deleteMeeting(api.meeting, session: identity)
            XCTAssertTrue(store.items.isEmpty, "Retry the idempotent deletion after the server recovers.")
        }
    }

    func testLocalCleanupFailureDoesNotResyncDeletedMeetingAfterRelaunch() async throws {
        let identity = session(), store = try DiskQueue(), api = UploadServer()
        defer { store.cleanup() }
        var item = recording(identity); item.meetingId = api.meeting
        try store.add(item); store.failRemoval = true
        let engine = SyncEngine(api: api, store: store, server: server)
        let deletion = RecordingDeletion(api: api, store: store, sync: engine, server: server)
        let warning = try await deletion.deleteMeeting(api.meeting, session: identity)
        XCTAssertNotNil(warning)
        try store.reload()
        XCTAssertEqual(store.items[0].workspaceDeleted, true)
        let requests = api.requests
        await SyncEngine(api: api, store: store, server: server).sync(session: identity, retry: item.id)
        XCTAssertEqual(api.requests, requests)
        store.failRemoval = false
        try await deletion.removeLocal(item.id, session: identity)
        try store.reload()
        XCTAssertTrue(store.items.isEmpty)
    }
}

private final class SuspendedUpload: UploadTransport {
    let entered = XCTestExpectation(description: "Upload reached server")
    var cancelled = false
    var calls = 0
    private var wait: Task<Void, Error>?
    func release() { wait?.cancel() }
    func uploadRequest(_ path: String, method: String, json: [String: Any]?, bytes: Data?) async throws -> Data {
        calls += 1
        let task = Task { try await Task.sleep(for: .seconds(30)) }
        wait = task
        entered.fulfill()
        await withTaskCancellationHandler {
            _ = try? await task.value
        } onCancel: { task.cancel() }
        if Task.isCancelled { cancelled = true; throw CancellationError() }
        return Data(#"{"state":"understanding","received_bytes":0}"#.utf8)
    }
}

@MainActor
private final class DiskQueue: RecordingSyncStore {
    let directory: URL
    var items: [LocalRecording] = []
    var error: String?
    var failRemoval = false
    var failSave = false
    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    func cleanup() { try? FileManager.default.removeItem(at: directory) }
    func delete(_ item: LocalRecording) throws {
        if failRemoval { throw CocoaError(.fileWriteNoPermission) }
        try RecordingInventory.remove(item, from: directory)
        items.removeAll { $0.id == item.id }
    }
    func audioURL(_ item: LocalRecording) -> URL { directory.appendingPathComponent(item.filename) }
    func hasAudio(_ item: LocalRecording) -> Bool { FileManager.default.fileExists(atPath: audioURL(item).path) }
    func add(_ item: LocalRecording, audio: Data = Data("fixture audio".utf8)) throws {
        try audio.write(to: audioURL(item)); try save(item)
    }
    func save(_ item: LocalRecording) throws {
        if failSave { throw CocoaError(.fileWriteOutOfSpace) }
        try Wire.encoder().encode(item).write(to: directory.appendingPathComponent("\(item.id).json"), options: .atomic)
        items.removeAll { $0.id == item.id }; items.append(item)
    }
    func reload() throws {
        items = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.map { try Wire.decoder().decode(LocalRecording.self, from: Data(contentsOf: $0)) }
    }
    func removeAudio(_ item: LocalRecording) throws {
        if failRemoval { throw CocoaError(.fileWriteNoPermission) }
        if hasAudio(item) { try FileManager.default.removeItem(at: audioURL(item)) }
    }
}

private final class UploadServer: UploadTransport {
    let id = UUID(), meeting = UUID()
    var state = "uploading", audio = Data()
    var creates = 0, completes = 0, requests = 0, retries = 0
    var loseChunkResponse = false, omitMeeting = false
    var duplicate = false
    var captureVersion = 2
    var createBody: [String: Any]?
    var meetingTitle: String?
    var nextError: Error?
    var requestLog: [(String, String)] = []
    var onDelete: (() -> Void)?
    var pauseNextStatus: XCTestExpectation?
    var statusCancelled = false
    func uploadRequest(_ path: String, method: String, json: [String: Any]?, bytes: Data?) async throws -> Data {
        requestLog.append((path, method))
        requests += 1
        if let error = nextError { nextError = nil; throw error }
        if method == "DELETE" { onDelete?() }
        if method == "GET", path == "/api/uploads/\(id)", let entered = pauseNextStatus {
            pauseNextStatus = nil; entered.fulfill()
            do { try await Task.sleep(for: .seconds(30)) }
            catch { statusCancelled = true; throw error }
        }
        let result: [String: Any]
        if path == "/api/uploads/config" {
            result = ["configured": true, "max_bytes": 1_000_000_000, "capture_version": captureVersion]
        } else if path == "/api/uploads/ack" { result = [:] }
        else if path == "/api/uploads" {
            creates += 1; createBody = json
            result = ["id": id.uuidString, "duplicate": duplicate, "meeting_id": meeting.uuidString]
        } else if path.contains("/chunk?offset=") {
            let offset = Int(path.split(separator: "=").last!)!
            if offset == audio.count { audio.append(bytes!) }
            if loseChunkResponse { loseChunkResponse = false; throw URLError(.networkConnectionLost) }
            result = ["received_bytes": audio.count]
        } else if path.hasSuffix("/complete") {
            completes += 1; state = "understanding"; result = ["state": state]
        } else if path.hasSuffix("/retry") {
            retries += 1; state = "uploading"; audio = Data()
            result = status()
        } else if path.hasSuffix("/attach") { result = ["meeting_id": meeting.uuidString] }
        else { result = status() }
        return try JSONSerialization.data(withJSONObject: result)
    }
    private func status() -> [String: Any] {
        var body: [String: Any] = ["state": state, "received_bytes": audio.count]
        if let meetingTitle { body["meeting_title"] = meetingTitle }
        if !omitMeeting && state != "uploading" && state != "failed_unreadable" { body["meeting_id"] = meeting.uuidString }
        return body
    }
}
