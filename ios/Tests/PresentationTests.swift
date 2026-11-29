import XCTest
import os
@testable import MolterraMobileCore

final class PresentationTests: XCTestCase {
    private func session(user: UUID = UUID(), org: UUID = UUID()) -> Session {
        Session(accessToken: "fixture", refreshToken: "fixture", user: Account(id: user, email: "fixture@example.com", fullName: nil),
                organization: Workspace(id: org, name: "Fixture"), role: "member")
    }

    func testResolvedBrandsAreScopedAndInvalidateChangedEvidence() {
        var cache = BrandResolutionCache()
        let owner = session(), now = Date()
        let request = BrandRequest(key: "meeting", title: "Figma planning", attendees: ["dana@figma.com"])
        let mark = CompanyMark(company: "Figma", domain: "figma.com")
        cache.insert(mark, for: request, session: owner, now: now)
        XCTAssertEqual(cache.mark(for: request, session: owner, now: now)?.domain, "figma.com")
        XCTAssertNil(cache.mark(for: request, session: session(user: owner.user.id), now: now))
        XCTAssertNil(cache.mark(for: request, session: session(org: owner.organization.id), now: now))
        XCTAssertNil(cache.mark(for: BrandRequest(key: "meeting", title: "Notion planning", attendees: request.attendees), session: owner, now: now))
        XCTAssertNil(cache.mark(for: BrandRequest(key: "meeting", title: request.title, attendees: ["pat@notion.so"]), session: owner, now: now))
        XCTAssertEqual(cache.mark(for: BrandRequest(key: "detail", title: request.title, attendees: request.attendees), session: owner, now: now)?.domain, "figma.com")
        XCTAssertNil(cache.mark(for: request, session: owner, now: now.addingTimeInterval(601)))
        cache.insert(mark, for: request, session: owner, now: now)
        cache.removeAll()
        XCTAssertNil(cache.mark(for: request, session: owner, now: now))
    }

    func testBrandCacheIsBoundedAndUnknownCompaniesRetryQuickly() {
        var cache = BrandResolutionCache(capacity: 1)
        let owner = session(), now = Date()
        let first = BrandRequest(key: "first", title: "Figma")
        let unknown = BrandRequest(key: "second", title: "New company")
        cache.insert(CompanyMark(company: "Figma", domain: "figma.com"), for: first, session: owner, now: now)
        cache.insert(CompanyMark(company: nil, domain: nil), for: unknown, session: owner, now: now)
        XCTAssertNil(cache.mark(for: first, session: owner, now: now))
        XCTAssertNotNil(cache.mark(for: unknown, session: owner, now: now))
        XCTAssertNil(cache.mark(for: unknown, session: owner, now: now.addingTimeInterval(16)))
    }

    func testRefreshKeepsOnlyMarksWhoseEvidenceIsUnchanged() {
        let original = BrandRequest(key: "meeting", title: "Figma", attendees: ["dana@figma.com"])
        let marks = ["meeting": CompanyMark(company: "Figma", domain: "figma.com")]
        XCTAssertEqual(BrandBatch(requests: [original]).retaining(marks, from: [original])["meeting"]?.domain, "figma.com")
        let renamed = BrandRequest(key: "meeting", title: "Notion")
        XCTAssertTrue(BrandBatch(requests: [renamed]).retaining(marks, from: [original]).isEmpty)
        XCTAssertTrue(BrandBatch(requests: []).retaining(marks, from: [original]).isEmpty)
        XCTAssertTrue(BrandBatch(requests: [original, renamed]).retaining(marks, from: [original]).isEmpty)
    }

    func testWaveformUsesMeasuredHistoryAndSettlesToSilence() {
        var waveform = AudioWaveform()
        for _ in 0..<60 { waveform.advance(level: 0, interval: 1.0 / 30) }
        XCTAssertTrue(waveform.bars.allSatisfy { $0 == 0 })
        for _ in 0..<12 { waveform.advance(level: 0.64, interval: 1.0 / 30) }
        XCTAssertGreaterThan(waveform.bars.last!, 0.7)
        XCTAssertEqual(waveform.bars.first!, 0, "Activity moves through measured history instead of animating every bar together.")
        for _ in 0..<150 { waveform.advance(level: 0, interval: 1.0 / 30) }
        XCTAssertTrue(waveform.bars.allSatisfy { $0 < 0.001 })
        for sample: Float in [.nan, .infinity, -1, 2] {
            waveform.advance(level: sample, interval: 0.1)
            XCTAssertTrue(waveform.bars.allSatisfy { $0.isFinite && (0...1).contains($0) })
        }
        XCTAssertEqual(waveform.bars.count, AudioWaveform.count)
        waveform.reset()
        XCTAssertTrue(waveform.bars.allSatisfy { $0 == 0 })
    }

    func testProviderFailuresHaveUsefulProductCopy() {
        XCTAssertEqual(MobileError.http(503, "Deepgram upstream error").errorDescription,
                       "Transcription is temporarily unavailable. Please try again.")
        XCTAssertEqual(MobileError.displayMessage("deepgram request timed out"), MobileError.displayMessage("DEEPGRAM failed"))
        XCTAssertEqual(MobileError.displayMessage("Reconnect your calendar."), "Reconnect your calendar.")
    }

    func testLogoDownloadIsSharedAndThenServedFromMemory() async {
        let started = expectation(description: "download started")
        let loader = SuspendedLogoLoader(started: started)
        let cache = LogoDataCache { url in try await loader.load(url) }
        let url = BrandIdentity.logoURL(domain: "figma.com")!
        async let first = cache.data(for: url)
        async let second = cache.data(for: url)
        await fulfillment(of: [started], timeout: 3)
        await loader.finish()
        let results = await [first, second]
        XCTAssertEqual(results, [Data([1, 2, 3]), Data([1, 2, 3])])
        let warm = await cache.data(for: url)
        XCTAssertEqual(warm, Data([1, 2, 3]))
        let count = await loader.calls
        XCTAssertEqual(count, 1)
    }

    func testClearingLogosPreventsAnInflightRequestRepopulatingTheCache() async {
        let started = expectation(description: "download started")
        let loader = SuspendedLogoLoader(started: started)
        let cache = LogoDataCache { url in try await loader.load(url) }
        let url = BrandIdentity.logoURL(domain: "figma.com")!
        async let first = cache.data(for: url)
        await fulfillment(of: [started], timeout: 3)
        await cache.removeAll()
        await loader.finish()
        let cleared = await first
        XCTAssertNil(cleared)
        let next = await cache.data(for: url)
        XCTAssertEqual(next, Data([1, 2, 3]))
        let count = await loader.calls
        XCTAssertEqual(count, 2)
    }

    func testFailedLogosRetryAfterCooldownAndEvictedLogosReload() async {
        let clock = OSAllocatedUnfairLock(initialState: Date())
        let loader = CountingLogoLoader()
        let cache = LogoDataCache(capacity: 1, now: { clock.withLock { $0 } }) { url in
            clock.withLock { $0.addTimeInterval(20) }
            return try await loader.load(url)
        }
        let first = BrandIdentity.logoURL(domain: "figma.com")!, second = BrandIdentity.logoURL(domain: "notion.so")!
        let failed = await cache.data(for: first)
        XCTAssertNil(failed)
        clock.withLock { $0.addTimeInterval(1) }
        _ = await cache.data(for: first)
        var count = await loader.calls
        XCTAssertEqual(count, 1)
        clock.withLock { $0.addTimeInterval(15) }
        let recovered = await cache.data(for: first)
        XCTAssertNotNil(recovered)
        _ = await cache.data(for: second)
        _ = await cache.data(for: first)
        count = await loader.calls
        XCTAssertEqual(count, 4)
    }

    func testLogoStreamStopsAtLimitWithoutContentLength() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LogoResponseFixture.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let base = URL(string: "https://logos.invalid")!
        let accepted = try await LogoDataCache.download(base.appendingPathComponent("at-limit"), using: session)
        XCTAssertEqual(accepted.count, 512 * 1024)
        do {
            _ = try await LogoDataCache.download(base.appendingPathComponent("over-limit"), using: session)
            XCTFail("Expected the stream to stop when the image exceeds 512 KiB")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .dataLengthExceedsMaximum)
        }
    }
}

private final class LogoResponseFixture: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "image/png"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(repeating: 0, count: 512 * 1024))
        if url.lastPathComponent == "over-limit" { client?.urlProtocol(self, didLoad: Data([0])) }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private actor SuspendedLogoLoader {
    let started: XCTestExpectation
    private(set) var calls = 0
    private var waiting: [CheckedContinuation<Data, Error>] = []
    private var finished = false
    init(started: XCTestExpectation) { self.started = started }
    func load(_ url: URL) async throws -> Data {
        calls += 1
        if finished { return Data([1, 2, 3]) }
        return try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            if calls == 1 { started.fulfill() }
        }
    }
    func finish() {
        finished = true
        for continuation in waiting { continuation.resume(returning: Data([1, 2, 3])) }
        waiting.removeAll()
    }
}

private actor CountingLogoLoader {
    private(set) var calls = 0
    func load(_ url: URL) throws -> Data {
        calls += 1
        if calls == 1 { throw URLError(.notConnectedToInternet) }
        return Data([1, 2, 3])
    }
}
