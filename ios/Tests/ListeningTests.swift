import AVFoundation
import XCTest
@testable import MolterraMobileCore

final class ListeningTests: XCTestCase {
    func testAACSurvivesWithoutNetworkingAndPCMIs16KMono() throws {
        for rate in [8_000.0, 16_000.0, 24_000.0, 44_100.0, 48_000.0] {
            for channels: AVAudioChannelCount in [1, 2] {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
                defer { try? FileManager.default.removeItem(at: url) }
                let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
                var writer: CaptureEncoder? = try CaptureEncoder(url: url, format: format)
                let frames: AVAudioFrameCount = 4410
                var bytes = 0
                var audiblePCM = false
                for chunk in 0..<20 {
                    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
                    buffer.frameLength = frames
                    for channel in 0..<Int(channels) {
                        for i in 0..<Int(frames) { buffer.floatChannelData![channel][i] = Float(sin(2 * Double.pi * 440 * Double(i + chunk * Int(frames)) / rate) * 0.1) }
                    }
                    let pcm = try writer!.append(buffer, includePCM: chunk < 10)
                    if chunk >= 10 { XCTAssertNil(pcm) } // offline half still goes to AAC
                    bytes += pcm?.count ?? 0
                    if let pcm, pcm.contains(where: { $0 != 0 }) { audiblePCM = true }
                }
                writer = nil // finalize the file before reopening it
                let saved = try AVAudioFile(forReading: url)
                XCTAssertEqual(saved.length, AVAudioFramePosition(frames * 20), accuracy: 2048)
                XCTAssertEqual(saved.fileFormat.channelCount, channels)
                let decoded = AVAudioPCMBuffer(pcmFormat: saved.processingFormat, frameCapacity: AVAudioFrameCount(saved.length))!
                try saved.read(into: decoded)
                let samples = try XCTUnwrap(decoded.floatChannelData?[0])
                let peak = (0..<Int(decoded.frameLength)).reduce(Float(0)) { max($0, abs(samples[$1])) }
                XCTAssertGreaterThan(peak, 0.05, "Saved AAC must contain the captured sound at \(rate) Hz")
                let expected = Double(frames * 10) / rate * 16_000 * 2
                XCTAssertEqual(Double(bytes), expected, accuracy: 1600)
                XCTAssertGreaterThan(bytes, 0)
                XCTAssertTrue(audiblePCM, "Live PCM must contain the captured sound")
            }
        }
    }

    private func card(_ suffix: String = "") throws -> LiveInsight {
        let payload: [String: Any] = ["title":"A pricing detail", "quote":"The approved price is $2,500 for 48 seats." + suffix,
            "source_title":"Order form", "source_url":"https://example.com/order", "kind":"pricing", "trigger":"What was the approved price?"]
        return try Wire.decoder().decode(LiveInsight.self, from: JSONSerialization.data(withJSONObject: payload))
    }
    func testInsightBudgetRejectsDuplicatesStaleAndUnrelatedReplies() throws {
        var budget = InsightBudget()
        let now = Date()
        let first = try card()
        XCTAssertFalse(budget.accept(first, now: now, requestedAt: now.addingTimeInterval(-21), recentSpeech: first.trigger))
        XCTAssertFalse(budget.accept(first, now: now, requestedAt: now, recentSpeech: "We have changed the topic."))
        XCTAssertTrue(budget.accept(first, now: now, requestedAt: now, recentSpeech: first.trigger))
        XCTAssertFalse(budget.accept(first, now: now.addingTimeInterval(90), requestedAt: now.addingTimeInterval(90), recentSpeech: first.trigger))
        let other = try card(" Subject to signature.")
        XCTAssertFalse(budget.accept(other, now: now.addingTimeInterval(59), requestedAt: now.addingTimeInterval(59), recentSpeech: other.trigger))
        XCTAssertTrue(budget.accept(other, now: now.addingTimeInterval(61), requestedAt: now.addingTimeInterval(61), recentSpeech: other.trigger))
        var nextSession = InsightBudget()
        XCTAssertTrue(nextSession.accept(first, now: now, requestedAt: now, recentSpeech: first.trigger))
    }
    func testWorkspaceNoteSourcesStayNativeAndCannotRedirect() throws {
        let json = #"{"title":"Previously agreed","quote":"The pilot includes 48 seats.","source_url":"/notes/call/00000000-0000-0000-0000-000000000003","kind":"decision","trigger":"What did the pilot include?"}"#
        let card = try Wire.decoder().decode(LiveInsight.self, from: Data(json.utf8))
        XCTAssertNotNil(card.meetingId)
        XCTAssertNil(card.url)
        var budget = InsightBudget()
        let now = Date()
        XCTAssertTrue(budget.accept(card, now: now, requestedAt: now, recentSpeech: card.trigger))
        let bad = json.replacingOccurrences(of: "000000000003", with: "000000000003?redirect=https://evil.example")
        let rejected = try Wire.decoder().decode(LiveInsight.self, from: Data(bad.utf8))
        XCTAssertNil(rejected.meetingId)
        XCTAssertNil(rejected.url)
    }

    func testBrandDomainsAreDataNotURLsOrGuessedNames() {
        XCTAssertEqual(BrandIdentity.logoURL(domain: "Acme.com")?.host, "img.logo.dev")
        XCTAssertEqual(BrandIdentity.logoURL(domain: "Acme.com")?.path, "/acme.com")
        for bad in ["Acme Incorporated", "https://acme.com", "acme.com?token=stolen", "../acme.com", "acme..com", "-acme.com", "acme.example"] {
            XCTAssertNil(BrandIdentity.logoURL(domain: bad), bad)
        }
        XCTAssertNil(BrandIdentity.logoURL(domain: nil))
        XCTAssertEqual(BrandIdentity.initials("Alex River"), "AR")
    }
    func testCalendarCarriesActualAttendeeEvidenceForBrandResolution() throws {
        let payload = #"{"id":"00000000-0000-0000-0000-000000000003","title":"Client catch-up","attendees":[{"email":"dana@figma.com","name":"Dana"},{"email":null,"name":"Guest"}]}"#
        let event = try Wire.decoder().decode(CalendarEvent.self, from: Data(payload.utf8))
        XCTAssertEqual(event.attendees?.compactMap(\.email), ["dana@figma.com"])
        XCTAssertEqual(event.displayTitle, "Client catch-up")
    }

    func testBrandResolutionMapsOnlyRequestedKeysAndPreservesAttendees() {
        let batch = BrandBatch(requests: [
            BrandRequest(key: "person-or-company-uuid-1", title: "Figma planning", attendees: ["dana@figma.com"]),
            BrandRequest(key: "person-or-company-uuid-2", title: "Notion")
        ])
        XCTAssertEqual(batch.payload[0]["key"] as? String, "M0")
        XCTAssertEqual(batch.payload[0]["attendees"] as? [String], ["dana@figma.com"])
        let marks = batch.map(["M1": CompanyMark(company: "Notion", domain: "notion.so"),
                               "unknown": CompanyMark(company: "Wrong", domain: "wrong.com")])
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks["person-or-company-uuid-2"]?.domain, "notion.so")
        XCTAssertNil(marks["person-or-company-uuid-1"])
        XCTAssertEqual(BrandIdentity.domain("malformed domain", or: "figma.com"), "figma.com")
        XCTAssertEqual(BrandIdentity.domain("stripe.com", or: "figma.com"), "stripe.com")
        XCTAssertNil(BrandIdentity.domain(nil, or: "https://figma.com"))
    }

}
