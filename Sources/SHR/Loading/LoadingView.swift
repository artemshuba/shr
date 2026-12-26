import SH1Game
import SH1Rendering
import SwiftUI

/// Harry runs through the black. See ``LoadingScreen``.
struct LoadingView: View {
    /// The picture of the original. Its pixels are as wide as they are high.
    private static let proportions: CGFloat = 4.0 / 3
    /// The part of the picture that ``RunPainter`` draws.
    private static let part = proportions * CGFloat(RunPainter.columns) / CGFloat(LoadingRun.columns)

    let screen: LoadingScreen
    let options: GameOptions

    var body: some View {
        TimelineView(.animation) { timeline in
            Color.black
                .aspectRatio(Self.proportions, contentMode: .fit)
                .overlay { LayerView(layer: screen.layer).aspectRatio(Self.part, contentMode: .fit) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: timeline.date) { last, now in
                    screen.tick(seconds: now.timeIntervalSince(last))
                }
        }
        .screenPosition(options)
    }
}

/// A layer that somebody else draws.
private struct LayerView: NSViewRepresentable {
    let layer: CALayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
