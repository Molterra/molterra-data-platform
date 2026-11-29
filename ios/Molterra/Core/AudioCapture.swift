import AVFoundation
import Foundation

/// The input tap owns the encoder and converter. Only the tiny status snapshot
/// and bounded stream continuation cross to the UI/network owners under lock.
/// Network backpressure drops LIVE frames, never the on-device recording.
struct LiveAudioFrame: Sendable { let sequence: UInt64; let bytes: Data }

final class AudioCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let url: URL
    private let lock = NSLock()
    private var seconds: Double = 0
    private var sequence: UInt64 = 0
    private var amplitude: Float = 0
    private var failure: String?
    private var subscription: (id: UUID, sink: AsyncStream<LiveAudioFrame>.Continuation)?
    private var format: AVAudioFormat?
    private var encoder: CaptureEncoder?
    private var tapInstalled = false
    private var suspended = false
    private var stopped = false

    @MainActor
    init(url: URL) throws {
        self.url = url
        try arm()
    }

    /// Builds the encoder and tap on the microphone's current hardware format.
    @MainActor
    private func arm() throws {
        let input = engine.inputNode
        let hardware = input.inputFormat(forBus: 0)
        guard hardware.sampleRate.isFinite, hardware.sampleRate > 0, hardware.channelCount > 0 else {
            throw MobileError.message("The microphone is unavailable. End any call or screen recording, then try again.")
        }
        let format = input.outputFormat(forBus: 0)
        self.format = format
        let encoder = try CaptureEncoder(url: url, format: format)
        #if os(iOS)
        // Apply to every newly created file, including a startup re-arm.
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: url.path)
        #endif
        lock.lock(); self.encoder = encoder; lock.unlock()
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock()
            let sink = self.subscription?.sink
            let encoder = self.encoder
            self.lock.unlock()
            guard let encoder else { return }
            let pcm: Data?
            do { pcm = try encoder.append(buffer, includePCM: sink != nil) }
            catch {
                self.lock.lock(); self.failure = "Audio storage failed. Check the recording that was saved."; self.lock.unlock()
                return
            }
            var power: Float = 0
            if let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                for i in 0..<Int(buffer.frameLength) { power += channel[i] * channel[i] }
                power = min(1, sqrt(power / Float(buffer.frameLength)) * 5)
            }
            self.lock.lock()
            self.seconds += Double(buffer.frameLength) / format.sampleRate
            self.sequence += 1
            let sequence = self.sequence
            self.amplitude = power
            self.lock.unlock()
            if let pcm { sink?.yield(LiveAudioFrame(sequence: sequence, bytes: pcm)) }
        }
        tapInstalled = true
        engine.prepare()
    }

    @MainActor
    func stream() -> (frames: AsyncStream<LiveAudioFrame>, finish: () -> Void) {
        let (frames, sink) = AsyncStream<LiveAudioFrame>.makeStream(bufferingPolicy: .bufferingNewest(8))
        let finish = { sink.finish() }
        guard !stopped else { finish(); return (frames, finish) }
        let id = UUID()
        sink.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            if self.subscription?.id == id { self.subscription = nil }
            self.lock.unlock()
        }
        lock.lock()
        let previous = subscription
        subscription = (id, sink)
        lock.unlock()
        previous?.sink.finish()
        return (frames, finish)
    }
    func snapshot() -> (Double, Float, String?) {
        lock.lock(); defer { lock.unlock() }; return (seconds, amplitude, failure)
    }
    @MainActor
    func start() async throws {
        guard !stopped else { throw MobileError.message("This recording has stopped. Start a new recording.") }
        suspended = false
        let duration = snapshot().0
        try await CaptureReadiness.start {
            guard self.engine.inputNode.outputFormat(forBus: 0) == self.format else {
                throw MobileError.message("The microphone changed. Start a new recording to use the current microphone.")
            }
            try self.engine.start()
            try await CaptureReadiness.wait(after: duration) {
                let state = self.snapshot()
                return (state.0, self.engine.isRunning && !self.stopped && !self.suspended, state.2)
            }
        } prepareRetry: {
            guard !self.stopped, !self.suspended, duration == 0 else { return false }
            self.engine.stop() // finish callbacks before deciding whether the file is empty
            let state = self.snapshot()
            guard state.0 == 0, state.2 == nil else { return false }
            // The route may settle after activation. Re-arm only an empty,
            // healthy file; never replace audio already captured during start.
            try self.rearm()
            return true
        }
    }

    @MainActor
    private func rearm() throws {
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        lock.lock(); encoder = nil; lock.unlock()
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try arm()
    }
    @MainActor func owns(_ engine: AVAudioEngine) -> Bool { self.engine === engine }
    @MainActor var isRunning: Bool { engine.isRunning }
    @MainActor func pause() { suspended = true; engine.pause() }
    @MainActor
    func stop() {
        guard !stopped else { return }
        stopped = true
        engine.stop()
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        lock.lock()
        encoder = nil
        let previous = subscription
        subscription = nil
        lock.unlock()
        previous?.sink.finish()
    }
}

/// Serial, tap-owned encoder. Tests drive this with synthetic audio to verify
/// both the durable AAC output and the exact 16kHz mono stream format.
final class CaptureEncoder {
    private let file: AVAudioFile
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    let input: AVAudioFormat
    init(url: URL, format: AVAudioFormat) throws {
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: format, to: output) else {
            throw MobileError.message("This microphone couldn't be prepared. Try the iPhone microphone.")
        }
        self.output = output; self.input = format; self.converter = converter
        // Let AAC choose a supported bitrate for the actual microphone format.
        // A fixed 96 kb/s fails for narrowband Bluetooth input (including 8 kHz).
        file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue],
            commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }
    func append(_ buffer: AVAudioPCMBuffer, includePCM: Bool) throws -> Data? {
        try file.write(from: buffer)
        guard includePCM else { return nil }
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16_000 / input.sampleRate) + 32)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: pcm, error: &conversionError) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true; state.pointee = .haveData; return buffer
        }
        // Conversion only affects live assistance. The AAC write already
        // succeeded and remains usable by the full post-recording ASR pass.
        guard status != .error, conversionError == nil, pcm.frameLength > 0, let data = pcm.int16ChannelData?[0] else { return nil }
        return Data(bytes: data, count: Int(pcm.frameLength) * MemoryLayout<Int16>.size)
    }
}
