import SHCore
@testable import SH1Assets
@testable import SH1Game

/// A Harry who walks to and fro in the last room and hits the boss by the clock. Times are Q12 seconds, distances native
/// Q12 on the map.
struct FinaleScript {
    /// Harry's chest over his feet, Q8.
    private static let chest = -260
    /// What the original measures the places of its bolts and its sparks from, native Q8.
    private static let boltOrigin = SIMD3(32768, 0, -16384), sparkOrigin = SIMD3(16384, 0, -16384)

    var difficulty = CombatDifficulty.normal
    var player: SIMD2<Int>
    /// His way in a second, X and Z, and when he turns back.
    var walk = SIMD2(0, 0), until = 0
    /// What a hit does, how often he hits and when he starts.
    var damage = 0, period = 0, first = 0
    var hasRounds = true
    /// When he dies, or 0.
    var dies = 0
    var tenths: Int

    /// - Parameter update: One update of the boss, with the damage that has hit it since the last one.
    func run(hz: Int = 25, _ update: (FinaleView, Int) -> Void) {
        var next = first, phase = 0
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, delta = (tick + 1) * 4096 / hz - now
            phase += 25
            let isPoll = phase >= hz
            if isPoll { phase -= hz }

            var hit = 0
            if period > 0 && now >= next {
                // The first update of the original clears what has hit it before.
                if tick > 0 { hit = damage }
                next += period
            }
            update(view(at: now, step: CombatStep(delta: delta, control: isPoll ? delta : 0)), hit)
        }
    }

    func place(at now: Int) -> SIMD3<Int> {
        var time = now
        if until > 0 {
            let part = now % (2 * until)
            time = part < until ? part : 2 * until - part
        }
        return [player.x + (walk.x * time) >> 12, 0, player.y + (walk.y * time) >> 12]
    }

    private func view(at now: Int, step: CombatStep) -> FinaleView {
        let harry = place(at: now)
        return FinaleView(
            step: step,
            harry: .init(
                position: harry, chest: [harry.x >> 4, Self.chest, harry.z >> 4], isDead: dies > 0 && now >= dies),
            difficulty: difficulty, hasRounds: hasRounds, isAhead: { _ in true },
            project: { point, _, _ in [point.x / 4, point.y / 4] })
    }

    // MARK: - Checksums

    /// Every bolt and every spark, as the reference run writes them.
    ///
    /// - Parameter palette: `field_E` of the sparks.
    static func values(of lightning: Lightning, palette: Int) -> [Int] {
        var values = [Int]()
        for (index, bolt) in lightning.bolts.enumerated() {
            guard let bolt else { continue }

            values += [index, bolt.kind.rawValue, bolt.timer, bolt.count, bolt.tail, bolt.head]
            values += [bolt.hasHit ? 1 : 0, bolt.hasSparked ? 1 : 0, Int(hash(bolt))]
        }
        for (index, spark) in lightning.sparks.enumerated() {
            guard let spark else { continue }

            let place = spark.position &- sparkOrigin &<< 4
            values += [index, spark.sprite * 16 + spark.frame, spark.rest, spark.wait, spark.isStarted ? 1 : 0]
            values += [spark.light, spark.fading, palette, spark.size, place.x, place.y, place.z]
        }
        return values
    }

    static func hash(_ values: [Int]) -> UInt32 {
        values.reduce(0) { $0 &* 31 &+ UInt32(truncatingIfNeeded: $1) }
    }

    private static func hash(_ bolt: LightningBolt) -> UInt32 {
        hash(
            bolt.segments.prefix(min(bolt.count, 29)).flatMap { segment in
                let bone = segment.bone, place = bone.offset &- boltOrigin
                let rows = [(place.x, bone.x), (place.y, bone.y), (place.z, bone.z)]
                return rows.flatMap { [$0, $1.x, $1.y, $1.z] } + [segment.roll, segment.light * 0x10101]
            })
    }
}
