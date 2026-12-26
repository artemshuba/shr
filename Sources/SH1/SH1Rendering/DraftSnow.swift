import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SHCore
import simd

/// The flakes of a ``RoomDraft``. The wind carries them a little way in, then they sink and melt.
@MainActor
final class DraftSnow {
    /// New flakes per second and opening.
    private static let rate: Float = 16
    /// Metres per second into the room, in a lull and in a puff.
    private static let push: ClosedRange<Float> = 0.5...1.7
    /// Seconds from one puff to the next.
    private static let puffs: Float = 5
    /// The share of the push that is left after each second.
    private static let calm: Float = 0.45
    /// Metres per second.
    private static let fall: ClosedRange<Float> = 0.35...0.7
    private static let sway: Float = 0.16
    /// Seconds that a flake lies before it is gone.
    private static let melting: Float = 2.5
    /// The longest step in seconds. A longer pause does not move the snow.
    private static let longestStep: Float = 0.1

    private struct Flake {
        var point, velocity: SIMD3<Float>
        let phase: Float
        /// Seconds on the ground, or `nil` in the air.
        var rest: Float?
    }

    private let draft: RoomDraft
    private let heights: [RoomHeights]
    private let sprites: Snowfall
    private var flakes: [[Flake]]
    private var due: [Float]
    private var time: Double?
    private var random = SystemRandomNumberGenerator()

    init(_ draft: RoomDraft, map: MapScene, parent: Node) {
        self.draft = draft
        let batches = map.batches + map.props.filter { $0.kind == draft.part }.flatMap(\.batches)
        heights = draft.openings.map { RoomHeights(batches, around: $0, direction: draft.direction) }
        flakes = draft.openings.map { _ in [] }
        due = draft.openings.map { _ in 0 }
        sprites = Snowfall(parent: parent, programmable: false)
    }

    /// Where the flakes are.
    var points: [SIMD3<Float>] { flakes.joined().map(\.point) }

    func update(
        parts: Set<MapProp.Kind>, time now: Double, view: CameraView, origin: SIMD3<Float>, fov: Float,
        color: SIMD3<Float>
    ) {
        let step = min(max(Float(now - (time ?? now)), 0), Self.longestStep)
        time = now
        if parts.contains(draft.part) {
            for index in draft.openings.indices { advance(index, by: step, at: Float(now)) }
        } else {
            for index in flakes.indices { flakes[index].removeAll() }
        }
        let shown = flakes.joined().map { flake in
            SnowFlake(point: flake.point, brightness: 1 - (flake.rest ?? 0) / Self.melting)
        }
        sprites.update(shown, view: view, origin: origin, fov: fov, color: color, isRound: true)
    }

    private func advance(_ index: Int, by step: Float, at time: Float) {
        for flake in flakes[index].indices { move(&flakes[index][flake], over: heights[index], by: step, at: time) }
        flakes[index].removeAll { $0.rest ?? 0 >= Self.melting }

        // The windows do not breathe together.
        let puff = 0.5 + 0.5 * sin((time / Self.puffs + Float(index) * 0.3) * 2 * .pi)
        due[index] += Self.rate * (0.4 + puff) * step
        while due[index] >= 1 {
            due[index] -= 1
            flakes[index].append(start(at: draft.openings[index], puff: puff))
        }
    }

    private func start(at opening: RoomDraft.Opening, puff: Float) -> Flake {
        func draw() -> Float { .random(in: 0...1, using: &random) }
        let share = SIMD3(draw(), draw(), draw())
        let push = Self.push.lowerBound + (Self.push.upperBound - Self.push.lowerBound) * puff * draw()
        let fall = Self.fall.lowerBound + (Self.fall.upperBound - Self.fall.lowerBound) * draw()
        return Flake(
            point: opening.low + (opening.high - opening.low) * share,
            velocity: draft.direction * push - [0, fall, 0], phase: draw() * 2 * .pi)
    }

    private func move(_ flake: inout Flake, over heights: RoomHeights, by step: Float, at time: Float) {
        if let rest = flake.rest {
            flake.rest = rest + step
            return
        }

        let sway = Self.sway * SIMD3(sin(time * 2.1 + flake.phase), 0, cos(time * 1.7 + flake.phase * 2))
        flake.point += (flake.velocity + sway) * step
        let left = pow(Self.calm, step)
        flake.velocity.x *= left
        flake.velocity.z *= left
        let ground = heights.height(at: [flake.point.x, flake.point.z])
        guard flake.point.y <= ground else { return }

        flake.point.y = ground
        flake.rest = 0
    }
}
