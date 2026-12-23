import Foundation
import SHCore
import simd

/// The enemy that a modern lock follows while aim is held.
///
/// The original looks for a target when the weapon comes up and loses it outside a cone. This lock
/// searches all around, keeps its enemy until it dies or leaves, and then moves on to the next one.
struct TargetFocus: Sendable {
    /// How far a held enemy can go before the lock ends, as a multiple of the search radius.
    private static let leash: Float = 1.2
    /// Turning around by this angle costs as much as doubling the distance.
    private static let costlyTurn: Float = .pi / 2

    /// Harry's view of the encounter on one update.
    struct Scene {
        let eye: SIMD3<Float>
        let yaw: Float
        /// Metres.
        let radius: Float
        let trace: CombatTrace
        /// The slots that can still fight.
        let living: Set<Int>

        fileprivate func bearing(_ slot: Int) -> Float? {
            offset(slot)?.yaw
        }

        fileprivate func distance(_ slot: Int) -> Float? {
            offset(slot).map(simd_length)
        }

        fileprivate func sees(_ slot: Int) -> Bool {
            guard let body = trace.bodies[slot] else { return false }

            return trace.first(from: eye, along: body.center - eye)?.index == slot
        }

        private func offset(_ slot: Int) -> SIMD2<Float>? {
            guard living.contains(slot), let body = trace.bodies[slot] else { return nil }

            return SIMD2(body.center.x - eye.x, body.center.z - eye.z)
        }
    }

    private(set) var slot: Int?
    /// The side of the next target, 1 for clockwise.
    private var side: Int?

    mutating func requestSwitch(to side: Int) {
        self.side = side
    }

    mutating func update(in scene: Scene) {
        defer { side = nil }
        guard let slot, let distance = scene.distance(slot), distance <= scene.radius * Self.leash else {
            self.slot = nearest(in: scene)
            return
        }

        if let side, let next = neighbor(of: slot, on: side, in: scene) { self.slot = next }
    }

    /// Prefers an enemy that stands, then a close one near Harry's facing.
    private func nearest(in scene: Scene) -> Int? {
        func cost(_ slot: Int) -> Float {
            let turn = abs(((scene.bearing(slot) ?? 0) - scene.yaw).wrapped)
            return (scene.distance(slot) ?? 0) * (1 + turn / Self.costlyTurn)
        }

        return candidates(in: scene).min { a, b in
            let fallen = (scene.trace.flagged.contains(a), scene.trace.flagged.contains(b))
            return fallen.0 != fallen.1 ? fallen.1 : cost(a) < cost(b)
        }
    }

    private func neighbor(of current: Int, on side: Int, in scene: Scene) -> Int? {
        guard let reference = scene.bearing(current) else { return nil }

        func turn(_ slot: Int) -> Float {
            ((scene.bearing(slot) ?? reference) - reference).wrapped * Float(side)
        }

        return candidates(in: scene).filter { $0 != current && turn($0) >= 0 }.min { turn($0) < turn($1) }
    }

    /// In slot order, so that ties resolve the same way every time.
    private func candidates(in scene: Scene) -> [Int] {
        scene.living.sorted().filter { slot in
            scene.distance(slot).map { $0 <= scene.radius } == true && scene.sees(slot)
        }
    }
}
