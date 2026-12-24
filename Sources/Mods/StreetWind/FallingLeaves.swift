import AtomicBase
import SH1Assets
import SH1Rendering
import SHCore
import simd

/// Leaves that the gusts tear from the crowns of the trees. They land in the street and are taken up again later.
@MainActor final class FallingLeaves {
    /// The most leaves at once.
    private static let count = 90
    /// Metres per second that tear a leaf off.
    private static let tear: Float = 1.5
    /// Leaves per second from one billboard of a crown for each metre per second beyond ``tear``.
    private static let rate: Float = 0.03
    /// Metres from the camera. Farther leaves would not be seen in the fog.
    private static let reach: Float = 26
    /// Metres around the center of a billboard.
    private static let crown: Float = 0.9
    /// Half a leaf in metres.
    private static let size: ClosedRange<Float> = 0.05...0.085
    /// The share of fresh leaves.
    private static let green: Float = 0.6

    var node: Node { litter.node }
    let litter: LooseLitter
    private let sprites: [SIMD3<Float>]
    private let origin: SIMD3<Float>
    private var random = LitterRandom(state: 813)
    private var clock: Double?
    /// The leaf that is taken up next.
    private var next = 0

    init(_ sprites: [MapScene.Sprite], litter: LooseLitter) {
        self.sprites = sprites.map(\.center)
        self.litter = litter
        origin = litter.origin
    }

    /// The leaves that wait in the trees.
    static func pieces() -> [LitterPiece] {
        var random = LitterRandom(state: 2208)
        let shapes: [LitterLeaf] = [.maple, .beech, .curled]
        return (0..<count).map { _ in
            let tints = random.next() < green ? LitterArt.greens : LitterArt.browns
            return LitterPiece(
                center: .zero, kind: .leaf(shapes[Int(random.next() * Float(shapes.count))]),
                variant: tints.lowerBound + Int(random.next() * Float(tints.count)), radius: random.next(size), yaw: 0,
                fold: 0.1 + 0.4 * random.next())
        }
    }

    func update(_ frame: StreetFrame) {
        let elapsed = Float(clock.map { min(max(0, frame.time - $0), 0.1) } ?? 0)
        clock = frame.time
        if elapsed > 0, let wind = frame.wind {
            let eye = frame.view.eye + origin
            for sprite in sprites where simd_distance(sprite, eye) < Self.reach {
                let flow = wind([sprite.x, sprite.z]), speed = simd_length(flow)
                guard speed > Self.tear, random.next() < (speed - Self.tear) * Self.rate * elapsed else { continue }

                release(from: sprite, flow: [flow.x, 0, flow.y], view: frame.view)
            }
        }
        litter.update(frame)
    }

    private func release(from sprite: SIMD3<Float>, flow: SIMD3<Float>, view: CameraView) {
        next = (next + 1) % litter.pieces.count
        // Never one that the player can see.
        guard litter.isHidden(litter.bodies.bodies[next].position, from: view) else { return }

        let place = sprite + (SIMD3(random.next(), random.next(), random.next()) * 2 - 1) * Self.crown
        let axis = simd_normalize(SIMD3(random.next(), random.next(), random.next()) * 2 - 1 + [0, 0.01, 0])
        let turn = simd_quatf(angle: random.next() * 2 * .pi, axis: axis)
        litter.release(next, at: place, velocity: flow / 2, turn: turn)
    }
}
