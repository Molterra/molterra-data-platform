import Foundation

struct Account: Codable, Equatable {
    let id: UUID
    let email: String
    let fullName: String?
}

struct Workspace: Codable, Equatable {
    let id: UUID
    let name: String
}

struct Session: Codable {
    let accessToken: String
    let refreshToken: String
    let user: Account
    let organization: Workspace
    let role: String
}

struct CalendarEvent: Decodable, Identifiable {
    let id: UUID
    let title: String?
    let startTime: Date?
    let endTime: Date?
    let location: String?
    let status: String?
    var attendees: [CalendarAttendee]? = nil
    var displayTitle: String { title ?? "Untitled meeting" }
}

struct CalendarAttendee: Decodable { let email: String? }

struct Segment: Decodable, Identifiable {
    let id: UUID
    let text: String
    let startMs: Int
    let speaker: String?
    let isFinal: Bool
}

struct UploadStatus: Decodable {
    let meetingTitle: String?
    let state: String
    let meetingId: UUID?
    let receivedBytes: Int64
    let error: String?

    var finished: Bool { state == "done" && meetingId != nil }
    var failed: Bool { state.hasPrefix("failed_") }
    var label: String {
        switch state {
        case "uploading": return "Sending recording"
        case "reading": return "Checking recording"
        case "transcribing": return "Writing your transcript"
        case "understanding": return "Adding to workspace memory"
        case "done": return "Added to workspace memory"
        case "mostly_silence": return "No speech transcribed"
        default: return "Needs attention"
        }
    }
}

/// A local recording belongs to exactly one identity AND server. Never infer
/// its destination from whoever happens to be signed in during a retry.
struct LocalRecording: Codable, Identifiable {
    let id: UUID
    let userId: UUID
    let orgId: UUID
    let server: String
    var title: String
    let createdAt: Date
    let eventId: UUID?
    var duration: TimeInterval = 0
    var phase: Phase = .recording
    var uploadId: UUID?
    var meetingId: UUID?
    var message: String?
    var attached = false
    // Optional so recordings saved by older app versions still decode.
    var retryCount: Int?
    var retryAfter: Date?
    var spoolRecoveries: Int?
    var confirmedUploadState: String?
    // A successful workspace deletion must not re-enter the upload queue if
    // local file cleanup needs a retry. Optional for older recording sidecars.
    var workspaceDeleted: Bool?
    var workspaceDeletionPending: Bool?
    var audioExtension: String?
    var inferTitle: Bool?
    var imported: Bool?

    enum Phase: String, Codable { case recording, queued, processing, failed, done, recovered }
    var fileExtension: String {
        let candidate = audioExtension?.lowercased() ?? "m4a"
        return AudioImportFiles.extensions.contains(candidate) ? candidate : "m4a"
    }
    var filename: String { "\(id.uuidString).\(fileExtension)" }
    var needsInferredTitle: Bool { inferTitle ?? (title == "In-person conversation") }

    func belongs(to session: Session, server: URL) -> Bool {
        userId == session.user.id && orgId == session.organization.id && self.server == server.absoluteString
    }
}

enum Wire {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: raw) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid timestamp"))
        }
        return decoder
    }
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

enum MobileError: LocalizedError {
    case message(String)
    case http(Int, String)
    var errorDescription: String? {
        switch self { case .message(let text), .http(_, let text): return Self.displayMessage(text) }
    }
    static func displayMessage(_ text: String) -> String {
        if text.localizedCaseInsensitiveContains("deepgram") {
            return "Transcription is temporarily unavailable. Please try again."
        }
        return text
    }
}

enum UploadOffset {
    /// Reject broken server offsets rather than skipping bytes or spinning.
    static func validate(_ offset: Int64, size: Int64) throws -> Int64 {
        guard offset >= 0, offset <= size else { throw MobileError.message("Invalid upload position. Your recording is still on this iPhone.") }
        return offset
    }
}
