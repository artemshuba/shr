import Foundation
import simd

/// The glass of the broken windows: sharedFunc_800CCB8C and sharedFunc_800CD1F8 of MAP0_S01.
struct GlassShards: Sendable {
    /// In the disc's axes, in metres and seconds.
    private struct Shard: Sendable {
        /// From the origin along X and Z. The height is that of the map.
        var position: SIMD3<Float>
        var velocity: SIMD3<Float>
        /// Seconds until it leaves the pane.
        var delay: Float
        var pitch, yaw: Float
        /// Radians a second.
        var spin = SIMD2<Float>.zero
        /// From 0 to 7.
        let weight: Int
        let cell: Int

        var area: Float { Float(weight * weight) }
    }

    /// MAP_PARTICLE_COUNT_MAX.
    private static let capacity = 300
    /// How far behind the pane the push comes from, in metres.
    private static let push = SIMD3<Float>(0.5, 0, 0)
    /// The pane stands across the X axis.
    private static let paneYaw = 1024
    private static let gravity: Float = 9.8
    /// Angle units of 4096 a turn, as radians.
    private static let unit = Float.pi / 2048
    /// The fastest spin, 0x7F of 0x80 units a second.
    private static let spinSteps: Float = 127, spinStep: Float = 128

    private var shards = [Shard]()
    /// Shared by all of the shards, as in the original: the second window moves what is left of the first.
    private var origin = SIMD2<Float>.zero
    private var size: Float = 0

    var isEmpty: Bool { shards.isEmpty }
    /// What the picture shows.
    var shown: [GlassShard] { shards.map(shown) }

    /// Fills a pane with shards, larger ones farther from the middle.
    mutating func smash(_ pane: GlassPane, random: inout CombatRandom) {
        origin = [pane.center.x, pane.center.z]
        size = pane.shardSize
        let half = pane.extent, reach = simd_length(half)

        var x = -half.x
        while x <= half.x {
            var y = -half.y
            while y <= half.y {
                // A hit draws again for the same place.
                let odds = max(1, 32 - Int(simd_length(SIMD2(x, y)) * 24 / reach))
                while random.rand16() % odds == 0 {}
                guard shards.count < Self.capacity else { return }

                shards.append(Self.shard(at: [x, y], of: pane, reach: reach, random: &random))
                y += (abs(y / half.y) + 3) * pane.spacing / 4
            }
            x += (abs(x / half.x) + 3) * pane.spacing / 4
        }
    }

    private static func shard(
        at point: SIMD2<Float>, of pane: GlassPane, reach: Float, random: inout CombatRandom
    ) -> Shard {
        func jitter(_ random: inout CombatRandom) -> Float {
            let range = Int(pane.spacing * 4096) / 2
            return Float(random.rand16() % range - range / 2) / 4096
        }
        func share(_ random: inout CombatRandom) -> Float { Float(64 + random.rand16() % 128) / 128 }
        func tilt(_ random: inout CombatRandom) -> Float { Float(random.rand16() % 512 - 255) }

        let across = point.x + jitter(&random), down = point.y + jitter(&random)
        let place = SIMD3(0, down, -across), distance = simd_length(place)
        let weight = random.rand16() % min(Int(distance * 6 / reach) + 3, 8), cell = random.rand16() % 16
        let way = simd_normalize(place + push)
        let speeds = SIMD3(share(&random), share(&random), share(&random)) * pane.speed
        return Shard(
            position: place + [0, pane.center.y, 0], velocity: way * speeds,
            // Speed in Q12 over 1024.
            delay: min(distance / (pane.speed * 4), 1),
            pitch: tilt(&random) * unit, yaw: (Float(paneYaw) + tilt(&random)) * unit, weight: weight, cell: cell)
    }

    mutating func advance(raw: Int, random: inout CombatRandom) {
        guard raw > 0 else { return }

        let seconds = Float(raw) / 4096
        for index in shards.indices {
            if shards[index].delay > 0 {
                Self.wait(&shards[index], seconds: seconds, random: &random)
            } else {
                Self.fly(&shards[index], seconds: seconds)
            }
        }
        // The original looks for the ground without the origin, where the map has none.
        shards.removeAll { $0.position.y > 0 }
    }

    private static func wait(_ shard: inout Shard, seconds: Float, random: inout CombatRandom) {
        shard.delay = max(0, shard.delay - seconds)
        guard shard.delay == 0 else { return }

        let velocity = shard.velocity
        func spin(_ side: Float, from angle: Float, random: inout CombatRandom) -> Float {
            let speed = Int(simd_length(SIMD2(side, velocity.z)) * 4096), spread = max(1, speed / 4)
            let steps = min(spinSteps, Float((speed + random.rand16() % spread - speed / 8) / 256))
            return (atan2(side, velocity.z) > angle ? 1 : -1) * steps * spinStep * unit
        }
        shard.spin = [
            spin(velocity.y, from: shard.pitch, random: &random), spin(velocity.x, from: shard.yaw, random: &random),
        ]
    }

    private static func fly(_ shard: inout Shard, seconds: Float) {
        let angle = atan2(shard.position.x, shard.position.z)
        let drag = (shard.area + 7) * 1.5 / 28 * seconds
        shard.velocity.x = brake(shard.velocity.x, by: drag * sin(angle))
        shard.velocity.z = brake(shard.velocity.z, by: drag * cos(angle))
        shard.velocity.y += gravity * seconds * Float(shard.weight + 9) / 16
        shard.position += shard.velocity * seconds
        shard.pitch += shard.spin.x * seconds
        shard.yaw += shard.spin.y * seconds
    }

    /// Nothing turns back.
    private static func brake(_ speed: Float, by amount: Float) -> Float {
        speed > 0 ? max(0, speed - amount) : speed < 0 ? min(0, speed - amount) : 0
    }

    private func shown(_ shard: Shard) -> GlassShard {
        let half = size * (shard.area + 4) / 16
        let turn = simd_quatf(angle: shard.yaw, axis: [0, 1, 0]) * simd_quatf(angle: shard.pitch, axis: [1, 0, 0])
        let center = shard.position + [origin.x, 0, origin.y]
        let corners = [SIMD3<Float>(-1, 1, 0), [1, 1, 0], [-1, -1, 0], [1, -1, 0]].map { corner in
            (center + turn.act(corner * half)) * SIMD3<Float>(1, -1, -1)
        }
        return GlassShard(corners: corners, cell: [shard.cell & 3, shard.cell >> 2])
    }
}
