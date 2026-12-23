/// Where Harry will be in a quarter of a second. All Stalkers share this
/// one guess, so it lives outside of them and advances once per update.
///
/// Native code samples Harry on every outer update. The samples here follow
/// the PAL poll, so a higher rate does not shorten the history. Between polls
/// the point keeps its distance to Harry.
struct StalkerForesight: Sendable {
    private struct Sample {
        var speed = 0, heading = 0
    }

    /// Updates before the first guess. Until then Stalkers aim at Harry.
    private static let warmup = 5

    /// Native X/Z offset from Harry to the point that Stalkers run for.
    private(set) var lead = SIMD2<Int>.zero
    /// The newest sample comes first.
    private var samples = [Sample](repeating: Sample(), count: 5)
    private var last = SIMD2<Int>.zero
    private var count = 0
    /// Q12 time since the last sample.
    private var elapsed = 0

    /// Once per update of the encounter, with Harry's native X/Z.
    mutating func follow(_ player: SIMD2<Int>, step: CombatStep) {
        elapsed += step.delta
        guard step.control > 0 else { return }

        observe(player)
        elapsed = 0
    }

    private mutating func observe(_ player: SIMD2<Int>) {
        guard elapsed > 0 else { return }

        let way = EnemyBearing([player.x - last.x, 0, player.y - last.y], yaw: 0)
        samples.removeLast()
        samples.insert(Sample(speed: Self.wrap(way.distance << 12) / elapsed, heading: way.heading), at: 0)
        last = player

        guard count == Self.warmup else {
            count += 1
            return
        }

        var turn = 0, gain = 0
        for (new, old) in zip(samples, samples.dropFirst()) {
            turn += GroanerMovement.signed(new.heading - old.heading)
            gain += new.speed - old.speed
        }
        let heading = samples[0].heading + (turn >> 2)
        let speed = samples[0].speed + (gain >> 2)
        lead = [
            Self.wrap(speed * CombatAngles.sine(heading)) >> 14,
            Self.wrap(speed * CombatAngles.sine(heading + 1024)) >> 14,
        ]
    }

    /// Native products keep their low 32 bits. Only a teleport gets there.
    private static func wrap(_ value: Int) -> Int { Int(Int32(truncatingIfNeeded: value)) }
}
