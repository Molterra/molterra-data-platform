import Foundation

/// An engine starting is not evidence that the microphone delivered audio.
/// Require a new, successfully saved buffer on both start and resume.
enum CaptureReadiness {
    /// A settling route gets one recovery attempt. The owner must establish
    /// that no audio or write failure exists before replacing an empty file.
    @MainActor
    static func start(attempt: () async throws -> Void, prepareRetry: () throws -> Bool) async throws {
        do { try await attempt() }
        catch {
            if error is CancellationError { throw error }
            try Task.checkCancellation()
            guard try prepareRetry() else { throw error }
            try await attempt()
        }
    }

    @MainActor
    static func wait(after duration: TimeInterval, timeout: Duration = .seconds(3),
                     sample: () -> (duration: TimeInterval, running: Bool, failure: String?)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            try Task.checkCancellation()
            let state = sample()
            if let failure = state.failure { throw MobileError.message(failure) }
            guard state.running else {
                throw MobileError.message("The microphone stopped before recording could begin. End any call or screen recording, then try again.")
            }
            if state.duration > duration { return }
            guard clock.now < deadline else {
                throw MobileError.message("No audio reached Molterra. End any call or screen recording, then start a new recording.")
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }
}

/// Measures missing buffers, not silence: a quiet room still delivers audio.
struct CaptureProgress {
    private var duration: TimeInterval
    private var lastProgress: TimeInterval

    init(duration: TimeInterval, now: TimeInterval) {
        self.duration = duration
        lastProgress = now
    }

    mutating func stalled(duration: TimeInterval, now: TimeInterval, paused: Bool) -> Bool {
        if paused || duration > self.duration {
            self.duration = duration
            lastProgress = now
        }
        return !paused && now - lastProgress >= 3
    }
}
