import Foundation

/// A short history of measured microphone levels, smoothed for display only.
/// Silence stays flat; no synthetic oscillation is added to recorded levels.
struct AudioWaveform {
    static let count = 33
    private var targets = [Double](repeating: 0, count: count)
    private(set) var bars = [Double](repeating: 0, count: count)
    private var sinceSample: TimeInterval = 0

    mutating func advance(level: Float, interval: TimeInterval) {
        guard interval.isFinite, interval > 0 else { return }
        let dt = min(interval, 0.1)
        let amplitude = level.isFinite ? sqrt(Double(min(1, max(0, level)))) : 0
        sinceSample += dt
        if sinceSample >= 1.0 / 15 {
            targets.removeFirst(); targets.append(amplitude)
            sinceSample.formTruncatingRemainder(dividingBy: 1.0 / 15)
        }
        let blend = -expm1(-dt / 0.045)
        for index in bars.indices { bars[index] += (targets[index] - bars[index]) * blend }
    }
    mutating func reset() { self = Self() }
}
