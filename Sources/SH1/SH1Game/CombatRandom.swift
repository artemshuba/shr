/// `g_RngSeed`, the one Rng_Rand32 state of the whole game. It goes on from the main menu to a new game and from map to
/// map, so no two visits bring the same enemies. Only demo playback restores the seed between game systems. Rendering
/// never advances it.
package struct CombatRandom: Sendable {
    enum Caller: Sendable {
        case sample, spawn, footsteps, flash, smokeSpawn, smokeUpdate
        case spread, radius, angle, blaster, damage, blood, replacement, drop, landing
        case poolSpawn, poolProbe
        case floor, enemyState, patrol, steering, decision, voice, pitch
        case flicker, fire, dust, acid, vibration, fume
    }

    struct Draw: Equatable, Sendable {
        let actor: Int?
        let caller: Caller
        let value: Int
    }

    private(set) var seed: UInt32
    private(set) var draws: [Draw]?
    var actor: Int?

    /// The numbers of a program that has just started.
    package init() { self.init(seed: 1514) }

    init(seed: UInt32 = 1514, recording: Bool = false) {
        self.seed = seed
        draws = recording ? [] : nil
    }

    // Demo_DemoRandSeedRestore rewinds the generator, not the diagnostic trace.
    mutating func restoreDemoSeed(_ recorded: UInt32?) {
        if let recorded { seed = recorded }
    }

    /// `Rng_SetSeed(0)`, which the last scenes begin with.
    mutating func restart() { seed = 0 }

    mutating func rand16(_ caller: Caller = .sample) -> Int {
        seed = seed &* 1664525 &+ 1013904223
        let value = Int(seed >> 17)
        draws?.append(Draw(actor: actor, caller: caller, value: value))
        return value
    }

    mutating func randomQ12(_ caller: Caller = .sample) -> Int {
        // Rng_RandQ12 in player_control.c mixes the same 15-bit result.
        let r = rand16(caller)
        return (((r * 2) ^ r) >> 3) & 4095
    }

    mutating func damageQ12(_ base: Int) -> Int {
        // Combat_HitApply scales each contact independently by 87.5...112.5%.
        base * ((18432 - randomQ12(.damage)) / 4)
    }
}
