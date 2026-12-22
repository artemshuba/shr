import SwiftUI
import AtomicBase

/// Sample Atomic's smoothed Metal completion rate independently of the simulation.
struct FrameRate: View {
    let runtime: SceneRuntime
    @State private var fps = 0

    var body: some View {
        Text(fps > 0 ? "\(fps) FPS" : "— FPS")
            .font(.system(.caption, design: .monospaced, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 5))
            .padding(10)
            .allowsHitTesting(false)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    fps = Int(runtime.renderer.stats.framesPerSecond.rounded())
                }
            }
    }
}
