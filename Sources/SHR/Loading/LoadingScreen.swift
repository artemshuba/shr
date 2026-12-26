import QuartzCore
import SH1Assets
import SH1Game
import SH1Rendering

/// Shows ``LoadingRun`` while a new game or a saved one loads.
///
/// A new map keeps the main thread busy for a moment as it goes to the GPU. By then the run is over, and its last
/// picture goes away without the main thread.
@MainActor
final class LoadingScreen {
    private struct Wait {
        let isOver: () -> Bool
        let end: CheckedContinuation<Void, Never>
    }

    /// The stage makes its shaders for the first of these frames, so the next one tells that they are there.
    private static let stageFrames = 2

    let layer = CALayer()
    private var run = LoadingRun()
    /// Nil until the models are there. The picture is still black then.
    private var painter: RunPainter?
    /// When the last picture has gone away. Nil during the run.
    private var end: ContinuousClock.Instant?
    /// How many frames the stage has drawn behind this screen since the end of the run.
    private var drawnFrames = 0
    private var wait: Wait?

    init() { layer.magnificationFilter = .linear }

    func begin(with painter: RunPainter) { self.painter = painter }

    /// Called once per display update.
    func tick(seconds: Double) {
        if end == nil, painter != nil {
            run.advance(seconds: seconds)
            painter?.paint(run, after: seconds)
            show(painter?.picture.image)
        }
        guard let wait, wait.isOver() else { return }

        self.wait = nil
        wait.end.resume()
    }

    /// The stage behind this screen has drawn a frame.
    func countFrame() {
        if end != nil { drawnFrames += 1 }
    }

    /// Returns when Harry has run long enough to be seen.
    func finishRun() async {
        await wait { [unowned self] in run.isLongEnough }
    }

    /// The trail of the last picture goes away, whatever the main thread does.
    func dissolve() {
        let pictures = painter?.farewell.compactMap(\.image) ?? []
        let seconds = Double(pictures.count) / LoadingRun.trailLevels
        end = .now + .seconds(seconds)
        show(pictures.last)

        let farewell = CAKeyframeAnimation(keyPath: #keyPath(CALayer.contents))
        farewell.values = pictures
        farewell.calculationMode = .discrete
        farewell.duration = seconds
        layer.add(farewell, forKey: nil)
        // It has to be on its way before the main thread gets busy.
        CATransaction.flush()
    }

    /// Returns when the picture is black and the game can go on behind it without a pause.
    func finish() async {
        await wait { [unowned self] in
            drawnFrames >= Self.stageFrames && end.map { ContinuousClock.now >= $0 } ?? true
        }
    }

    private func wait(until isOver: @escaping () -> Bool) async {
        await withCheckedContinuation { wait = Wait(isOver: isOver, end: $0) }
    }

    private func show(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }
}

extension MenuPainter.Picture {
    fileprivate var image: CGImage? { CGImage.make(width: width, height: height, data: rgba) }
}
