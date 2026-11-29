import XCTest
@testable import MolterraMobileCore

final class CaptureReadinessTests: XCTestCase {
    @MainActor
    func testSettlingMicrophoneGetsOneRecoveryAttempt() async throws {
        var attempts = 0
        var recoveries = 0
        try await CaptureReadiness.start {
            attempts += 1
            if attempts == 1 { throw MobileError.message("Route changed") }
        } prepareRetry: {
            recoveries += 1
            return true
        }
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(recoveries, 1)
    }

    @MainActor
    func testFailedRecoveryIsBoundedAndOwnedAudioCannotBeReplaced() async {
        for mayReplaceEmptyFile in [true, false] {
            var attempts = 0
            var recoveries = 0
            do {
                try await CaptureReadiness.start {
                    attempts += 1
                    throw MobileError.message("Microphone unavailable")
                } prepareRetry: {
                    recoveries += 1
                    return mayReplaceEmptyFile
                }
                XCTFail("A permanently unavailable microphone must fail")
            } catch { XCTAssertEqual(error.localizedDescription, "Microphone unavailable") }
            XCTAssertEqual(attempts, mayReplaceEmptyFile ? 2 : 1)
            XCTAssertEqual(recoveries, 1)
        }
    }

    @MainActor
    func testCancelledStartupDoesNotRecreateTheRecordingFile() async {
        var recoveries = 0
        let task = Task { @MainActor in
            try await CaptureReadiness.start {
                try Task.checkCancellation()
            } prepareRetry: {
                recoveries += 1
                return true
            }
        }
        task.cancel()
        do { try await task.value; XCTFail("Cancelled startup must fail") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(recoveries, 0)
    }

    @MainActor
    func testRunningEngineWithoutBuffersCannotBecomeReady() async {
        do {
            try await CaptureReadiness.wait(after: 0, timeout: .milliseconds(30)) { (0, true, nil) }
            XCTFail("A running engine with no audio must not open the recorder")
        } catch { XCTAssertTrue(error.localizedDescription.contains("No audio reached")) }
    }

    @MainActor
    func testResumeRequiresNewAudioInsteadOfOldSavedDuration() async {
        do {
            try await CaptureReadiness.wait(after: 10, timeout: .milliseconds(30)) { (10, true, nil) }
            XCTFail("Previously saved audio cannot prove that resume worked")
        } catch { XCTAssertTrue(error.localizedDescription.contains("No audio reached")) }
        do {
            try await CaptureReadiness.wait(after: 10) { (10.1, true, nil) }
        } catch { XCTFail("New saved audio should make resume ready: \(error)") }
    }

    @MainActor
    func testEngineStoppingBeforeFirstBufferFailsWithoutWaitingForTimeout() async {
        do {
            try await CaptureReadiness.wait(after: 0) { (0, false, nil) }
            XCTFail("An engine reset before the first buffer must not be ignored")
        } catch { XCTAssertTrue(error.localizedDescription.contains("microphone stopped")) }
    }

    @MainActor
    func testStorageFailureCannotBeMistakenForSuccessfulMicrophoneCapture() async {
        do {
            try await CaptureReadiness.wait(after: 0) { (0.1, true, "Audio storage failed") }
            XCTFail("Receiving audio is insufficient when its durable write failed")
        } catch { XCTAssertEqual(error.localizedDescription, "Audio storage failed") }
    }

    @MainActor
    func testCancellationStopsWaitingForAudio() async {
        let sampled = expectation(description: "The running engine has been sampled")
        sampled.assertForOverFulfill = false
        let task = Task { @MainActor in
            try await CaptureReadiness.wait(after: 0) {
                sampled.fulfill()
                return (0, true, nil)
            }
        }
        await fulfillment(of: [sampled], timeout: 1)
        task.cancel()
        do { try await task.value; XCTFail("Cancellation must stop microphone startup") }
        catch { XCTAssertTrue(error is CancellationError) }
    }

    func testMissingBuffersStopCaptureButSilenceAndPauseDoNot() {
        var capture = CaptureProgress(duration: 0, now: 100)
        // Silent buffers still advance duration; this is not a voice detector.
        XCTAssertFalse(capture.stalled(duration: 1, now: 101, paused: false))
        XCTAssertFalse(capture.stalled(duration: 2, now: 102, paused: false))
        XCTAssertFalse(capture.stalled(duration: 2, now: 104.9, paused: false))
        XCTAssertTrue(capture.stalled(duration: 2, now: 105, paused: false))
        XCTAssertFalse(capture.stalled(duration: 2, now: 200, paused: true))
        // A successful resume resets the deadline, even after a long pause.
        capture = CaptureProgress(duration: 2.1, now: 201)
        XCTAssertFalse(capture.stalled(duration: 2.2, now: 202, paused: false))
        XCTAssertTrue(capture.stalled(duration: 2.2, now: 205, paused: false))
    }
}
