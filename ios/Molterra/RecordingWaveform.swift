import SwiftUI

struct RecordingWaveform: View {
    let store: RecordingStore
    let paused: Bool
    let recording: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var waveform = AudioWaveform()
    private var animating: Bool { recording && !paused && !reduceMotion && scenePhase == .active }

    var body: some View {
        Canvas { context, size in
            let spacing = size.width / CGFloat(AudioWaveform.count)
            let width = max(2, min(4, spacing * 0.45))
            for (index, amplitude) in waveform.bars.enumerated() {
                let height = 4 + CGFloat(amplitude) * max(0, size.height - 4)
                let rect = CGRect(x: CGFloat(index) * spacing + (spacing - width) / 2,
                                  y: (size.height - height) / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                             with: .color(Palette.mint.opacity(paused ? 0.3 : 0.85)))
            }
        }.frame(height: 62)
            .accessibilityLabel(paused ? "Microphone paused" : "Microphone level")
            .task(id: animating) {
                waveform.reset()
                guard animating else { return }
                var last = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    let now = ProcessInfo.processInfo.systemUptime
                    waveform.advance(level: store.microphoneLevel, interval: now - last)
                    last = now
                    do { try await Task.sleep(for: .seconds(1.0 / 30)) } catch { return }
                }
            }
    }
}
