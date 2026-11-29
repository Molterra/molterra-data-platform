import XCTest
@testable import MolterraMobileCore

final class CoreTests: XCTestCase {
    func testRecordingCannotMoveToAnotherAccountWorkspaceOrServer() throws {
        let user = Account(id: UUID(), email: "person@example.com", fullName: nil)
        let org = Workspace(id: UUID(), name: "Example")
        let session = Session(accessToken: "fixture", refreshToken: "fixture", user: user, organization: org, role: "member")
        let server = URL(string: "https://example.com")!
        let item = LocalRecording(id: UUID(), userId: user.id, orgId: org.id, server: server.absoluteString, title: "Client meeting", createdAt: Date(), eventId: nil)
        XCTAssertTrue(item.belongs(to: session, server: server))
        XCTAssertFalse(item.belongs(to: session, server: URL(string: "https://different.example.com")!))
        let otherUser = Session(accessToken: "fixture", refreshToken: "fixture", user: Account(id: UUID(), email: user.email, fullName: nil), organization: org, role: "member")
        XCTAssertFalse(item.belongs(to: otherUser, server: server))
        let otherOrg = Session(accessToken: "fixture", refreshToken: "fixture", user: user, organization: Workspace(id: UUID(), name: "Example"), role: "member")
        XCTAssertFalse(item.belongs(to: otherOrg, server: server))
    }

    func testActualBackendDatesAndNullableMeetingFieldsDecode() throws {
        let raw = #"{"rows":[{"session_id":"00000000-0000-0000-0000-000000000001","headline":"On site","status":"ready","uploaded":true,"occurred_at":"2026-09-07T14:30:05.123456Z","duration_min":null}]}"#
        let page = try Wire.decoder().decode(CallPage.self, from: Data(raw.utf8))
        XCTAssertEqual(page.rows.first?.headline, "On site")
        XCTAssertNotNil(page.rows.first?.occurredAt)
        XCTAssertNil(page.rows.first?.durationMin)
    }

    func testQueueRoundTripPreservesResumeIdentity() throws {
        var item = LocalRecording(id: UUID(), userId: UUID(), orgId: UUID(), server: "https://example.com", title: "Client", createdAt: Date(), eventId: UUID())
        item.phase = .processing; item.uploadId = UUID(); item.attached = true
        let restored = try Wire.decoder().decode(LocalRecording.self, from: Wire.encoder().encode(item))
        XCTAssertEqual(restored.uploadId, item.uploadId)
        XCTAssertEqual(restored.eventId, item.eventId)
        XCTAssertEqual(restored.userId, item.userId)
        XCTAssertEqual(restored.phase, .processing)
        XCTAssertTrue(restored.attached)
    }

    func testNoDeletionBeforeTerminalProcessingStatus() {
        for state in ["reading", "transcribing", "understanding", "failed_understand", "unexpected_state"] {
            XCTAssertFalse(UploadStatus(meetingTitle: nil, state: state, meetingId: UUID(), receivedBytes: 1024, error: nil).finished)
        }
        XCTAssertTrue(UploadStatus(meetingTitle: nil, state: "done", meetingId: UUID(), receivedBytes: 1024, error: nil).finished)
        XCTAssertFalse(UploadStatus(meetingTitle: nil, state: "mostly_silence", meetingId: UUID(), receivedBytes: 1024, error: nil).finished)
    }

    func testResumeCannotSkipBeyondFileOrUseNegativeOffset() throws {
        XCTAssertThrowsError(try UploadOffset.validate(-1, size: 200))
        XCTAssertThrowsError(try UploadOffset.validate(201, size: 200))
        XCTAssertEqual(try UploadOffset.validate(120, size: 200), 120)
    }
}

extension CoreTests {
    func testSearchQueryCannotBecomeAnotherEndpoint() {
        let path = APIQuery.path("/api/notes/memory", items: ["q": "A&B / #client?", "cursor": nil])
        let parsed = URLComponents(string: path)!
        XCTAssertEqual(parsed.path, "/api/notes/memory")
        XCTAssertEqual(parsed.queryItems?.first?.value, "A&B / #client?")
        XCTAssertNil(APIQuery.safeLink("javascript:alert(1)"))
        XCTAssertNil(APIQuery.safeLink("https://user:password@example.com"))
        XCTAssertNotNil(APIQuery.safeLink("https://example.com/source"))
    }

    func testSparseBackendNotesAndMemoryDecodeWithoutInventingValues() throws {
        let raw = #"{"headline":"Onsite", "tldr":null, "status":"pending", "attendees":[], "sections":[], "callouts":[], "left_open":[], "sources":[]}"#
        let note = try Wire.decoder().decode(CallNote.self, from: Data(raw.utf8))
        XCTAssertNil(note.tldr)
        XCTAssertEqual(note.status, "pending")
        let memory = #"{"name":"Client", "people":[], "facts":[{"text":"Starts Monday", "cite":null, "at":null}], "decisions":[], "meetings":[{"session_id":null,"gist":"An email thread","url":null}]}"#
        let record = try Wire.decoder().decode(MemoryNote.self, from: Data(memory.utf8))
        XCTAssertNil(record.meetings.first?.sessionId)
        XCTAssertNil(record.facts.first?.cite)
    }
}
