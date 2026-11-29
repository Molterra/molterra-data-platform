#if DEBUG
import AVFoundation
import Foundation

/// Compiled out of TestFlight/Release builds. The UI suite exercises native
/// navigation against deterministic API fixtures; it does not claim live ASR.
enum UITestSupport {
    // Synthetic display samples only; this preview never opens the microphone.
    static func microphoneLevel(at time: TimeInterval) -> Float {
        let phrase = max(0, sin(time * 2.3))
        return Float(phrase * (0.08 + 0.52 * abs(sin(time * 8.7))))
    }
    static var signInPreview: Bool { ProcessInfo.processInfo.arguments.contains("--sign-in-preview") }
    static var longCopy: Bool { ProcessInfo.processInfo.arguments.contains("--long-copy") }
    static var recordingPreview: Bool { ProcessInfo.processInfo.arguments.contains("--recording-preview") }
    static var recordingFailure: Bool { ProcessInfo.processInfo.arguments.contains("--recording-failure") }
    static var syncPreview: Bool { ProcessInfo.processInfo.arguments.contains("--sync-preview") }
    static var historyPreview: Bool { ProcessInfo.processInfo.arguments.contains("--history-preview") }
    static var privacyPreview: Bool { ProcessInfo.processInfo.arguments.contains("--privacy-preview") }
    static var deleteFailure: Bool { ProcessInfo.processInfo.arguments.contains("--delete-failure") }
    static var unreadableRecording: Bool { ProcessInfo.processInfo.arguments.contains("--unreadable-recording") }
    static var recordingDeletionPreview: Bool { ProcessInfo.processInfo.arguments.contains("--recording-deletion-preview") }
    static var missingSidecar: Bool { ProcessInfo.processInfo.arguments.contains("--missing-sidecar") }
    static var meetingDeleteFailure: Bool { ProcessInfo.processInfo.arguments.contains("--meeting-delete-failure") }
    static let deletionState = MeetingDeletionPreviewState()
    static let historyState = HistoryPreviewState()
    static let syncState = SyncPreviewState()
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--ui-testing") }
    static var importPreview: Bool { ProcessInfo.processInfo.arguments.contains("--import-preview") }
    static func importFixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Call recording.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000)!
        buffer.frameLength = 16000
        for index in 0..<16000 { buffer.floatChannelData![0][index] = Float(sin(Double(index) * 0.04) * 0.1) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }
    static let session = Session(accessToken: "ui-fixture", refreshToken: "ui-fixture", user: Account(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, email: "fixture@example.com", fullName: longCopy ? "Alexandria Montserrat de la Vega" : "Alex"), organization: Workspace(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Northstar Studio"), role: "member")
    static var recordingOwner: Session {
        guard ProcessInfo.processInfo.arguments.contains("--other-recording-workspace") else { return session }
        return Session(accessToken: session.accessToken, refreshToken: session.refreshToken, user: session.user,
                       organization: Workspace(id: UUID(uuidString: "00000000-0000-0000-0000-000000000019")!, name: "Other workspace"),
                       role: session.role)
    }
}
final class MeetingDeletionPreviewState: @unchecked Sendable {
    private let lock = NSLock()
    private var removed = false
    var deleted: Bool { lock.lock(); defer { lock.unlock() }; return removed }
    func delete() { lock.lock(); defer { lock.unlock() }; removed = true }
}
final class HistoryPreviewState: @unchecked Sendable {
    private let lock = NSLock()
    private var expanded = false
    func page(_ request: URLRequest) -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let cursor = items.first { $0.name == "cursor" }?.value
        let query = items.first { $0.name == "q" }?.value
        func row(_ id: Int, _ headline: String) -> [String: Any] {
            ["session_id": "00000000-0000-0000-0000-00000000000\(id)", "headline": headline,
             "status": "ready", "uploaded": true, "channel": "in_person"]
        }
        if query != nil { return ["rows": [row(5, "Search match")]] }
        if cursor == "older" && !expanded {
            expanded = true
            return ["rows": [row(4, "An older conversation")]]
        }
        if cursor == "refreshed-older" { return ["rows": [row(4, "Older conversation updated")]] }
        if cursor != nil { return ["rows": []] } // Reusing a stale cursor loses history.
        return ["rows": [row(3, expanded ? "Latest conversation updated" : "The latest conversation")],
                "cursor": expanded ? "refreshed-older" : "older"]
    }
}
final class SyncPreviewState: @unchecked Sendable {
    private let lock = NSLock()
    private var polls = 0
    private var memoryOpened = false
    var finished: Bool { lock.lock(); defer { lock.unlock() }; return polls >= 1 }
    func openMemory() { lock.lock(); defer { lock.unlock() }; memoryOpened = true }
    func poll() -> Bool { lock.lock(); defer { lock.unlock() }; if memoryOpened { polls += 1 }; return polls >= 1 }
}
final class FixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let meeting = "00000000-0000-0000-0000-000000000003"
        let company = "00000000-0000-0000-0000-000000000004"
        let date = ISO8601DateFormatter().string(from: Date())
        let headline = UITestSupport.longCopy ? "The onsite visit — planning the autumn launch with the international customer experience team" : "The onsite visit"
        let companyName = UITestSupport.syncPreview && UITestSupport.syncState.finished ? "Figma · Synced conversation" : UITestSupport.longCopy ? "Figma · International Customer Experience" : "Figma"
        let path = request.url!.path
        // Hold the real logout request open until the transition test ends.
        if path == "/auth/logout" && ProcessInfo.processInfo.arguments.contains("--hold-logout") { return }
        let payload: Any
        var statusCode = 200
        switch path {
        case "/api/uploads/config": payload = ["configured": true, "capture_version": 2, "max_bytes": 1073741824]
        case "/api/uploads/ack": payload = [:]
        case "/api/uploads": payload = ["id": "00000000-0000-0000-0000-000000000011", "duplicate": true, "meeting_id": meeting]
        case "/api/uploads/00000000-0000-0000-0000-000000000011":
            payload = ["state": "done", "meeting_title": "Imported client call", "meeting_id": meeting, "received_bytes": 0]
        case "/api/profile/account":
            // A real DELETE must be submitted; opening settings never deletes.
            if request.httpMethod != "DELETE" || UITestSupport.deleteFailure {
                statusCode = 409
                payload = ["error": "Transfer your shared workspace before deleting this account."]
            } else { statusCode = 204; payload = [:] }
        case "/api/uploads/00000000-0000-0000-0000-000000000009":
            payload = ["state": UITestSupport.syncState.poll() ? "done" : "understanding", "received_bytes": 42, "meeting_id": meeting]
        case "/auth/code/request": payload = ["ok": true]
        case "/auth/login": payload = ["mfa_token": "fixture-mfa-challenge"]
        case "/api/calendar/events": payload = ["events": [["id": meeting, "title": "Figma · Client catch-up", "start_time": ISO8601DateFormatter().string(from: Date().addingTimeInterval(3600)), "location": "In person"]]]
        case "/api/logos/resolve":
            var body = request.httpBody
            if body == nil, let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                var data = Data()
                while stream.hasBytesAvailable {
                    let count = stream.read(&bytes, maxLength: bytes.count)
                    if count <= 0 { break }
                    data.append(contentsOf: bytes.prefix(count))
                }
                body = data
            }
            let object = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let items = object?["items"] as? [[String: Any]] ?? []
            var results: [String: Any] = [:]
            for item in items {
                guard let key = item["key"] as? String, let title = item["title"] as? String else { continue }
                for (company, domain) in [("Figma", "figma.com"), ("Notion", "notion.so"), ("Linear", "linear.app"), ("Stripe", "stripe.com")] {
                    if title.localizedCaseInsensitiveContains(company) || (company == "Figma" && title == "The onsite visit") {
                        results[key] = ["company": company, "domain": domain]
                    }
                }
            }
            payload = ["results": results]
        case "/meetings": payload = [["id": meeting, "title": headline, "status": "completed", "created_at": date]]
        case "/api/notes/calls":
            if UITestSupport.deletionState.deleted { payload = ["rows": []] }
            else if UITestSupport.historyPreview { payload = UITestSupport.historyState.page(request) }
            else { payload = ["rows": [["session_id": meeting, "headline": headline, "counterpart": ["name":"Figma"], "channel":"in_person", "tldr": "The pilot starts on Monday.", "occurred_at": date, "duration_min": 24, "status": "ready", "uploaded": true]]] }
        case "/api/notes/call/\(meeting)":
            if request.httpMethod == "DELETE" {
                if UITestSupport.meetingDeleteFailure {
                    statusCode = 403; payload = ["error": "You do not have permission to delete this meeting."]
                } else {
                    UITestSupport.deletionState.delete(); payload = ["ok": true, "deleted": true]
                }
            } else if UITestSupport.deletionState.deleted { statusCode = 404; payload = ["error": "Meeting deleted."] }
            else { payload = ["headline": headline, "counterpart": ["name":"Figma"], "channel":"in_person", "tldr": "The pilot starts on Monday.", "status": "ready", "attendees": ["Alex", "Dana"], "sections": [["title": "Agreed in the room", "bullets": [["text": "Dana will send the pilot brief.", "at_ms": 12000]]]], "callouts": [], "left_open": [], "sources": []] }
        case "/meetings/\(meeting)/segments": payload = [["id": meeting, "text": "Dana will send the pilot brief.", "start_ms": 12000, "is_final": true]]
        case "/api/notes/memory":
            if UITestSupport.syncPreview { UITestSupport.syncState.openMemory() }
            payload = ["rows": [
            ["entity_id": company, "name": companyName, "kind": "company", "domain": "figma.com", "relation": "Design partner", "meetings": 3, "threads": 2],
            ["entity_id": "00000000-0000-0000-0000-000000000005", "name": "Notion", "kind": "company", "relation": "Workspace tools", "meetings": 5, "threads": 4],
            ["entity_id": "00000000-0000-0000-0000-000000000006", "name": "Stripe", "kind": "company", "domain": "stripe.com", "relation": "Payments partner", "meetings": 2, "threads": 6],
            ["entity_id": "00000000-0000-0000-0000-000000000007", "name": "Linear", "kind": "company", "domain": "linear.app", "relation": "Product team", "meetings": 4, "threads": 3],
            ["entity_id": "00000000-0000-0000-0000-000000000008", "name": "Dana Chen", "kind": "person", "domain": "figma.com", "relation": "Design lead · Figma", "meetings": 3, "threads": 2]
        ]]
        case "/api/notes/memory/00000000-0000-0000-0000-000000000005": payload = ["name": "Notion", "kind": "company", "relation": "Workspace tools", "stands": "The team is preparing its shared workspace.", "people": [], "facts": [], "decisions": [], "meetings": []]
        case "/api/notes/memory/\(company)": payload = ["name": "Figma", "kind": "company", "domain": "figma.com", "relation": "Client", "stands": "The pilot starts on Monday.", "people": [["name": "Dana", "role_tag": "Pilot lead"]], "facts": [["text": "The client wants an onsite pilot.", "cite": "Onsite visit · 00:12"]], "decisions": [], "meetings": [["session_id": meeting, "gist": headline]]]
        default: payload = [:]
        }
        let data = try! JSONSerialization.data(withJSONObject: payload)
        let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}
#endif
